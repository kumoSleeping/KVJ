//! 解码：文件 → 单声道 f32 PCM（分析用 22050 Hz；展示波形可保留源采样率）。
//!
//! Python 版是起 ffmpeg 子进程解码。这里换成 symphonia + rubato，纯 Rust：
//! - 安卓上没法 spawn ffmpeg，这是上安卓的必要条件；
//! - 顺带修好一个真实缺陷——现在没装 ffmpeg 的用户**连 BPM 都分析不了**，
//!   换成内建解码之后开箱即用。

use std::collections::HashMap;
use std::fs::File;
use std::path::Path;
use std::sync::{Arc, Mutex, OnceLock};

use anyhow::{bail, Context, Result};
use symphonia::core::audio::{AudioBufferRef, SampleBuffer};
use symphonia::core::codecs::{DecoderOptions, CODEC_TYPE_NULL};
use symphonia::core::formats::FormatOptions;
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::MetadataOptions;
use symphonia::core::probe::Hint;

pub const DEFAULT_SR: u32 = 22050;

// A decoded packet is normally a few KiB. Bound the conversion allocation before entering
// Symphonia's infallible allocator; this is not a limit on track length or source file size.
const MAX_PACKET_SAMPLES: usize = 4 * 1024 * 1024;

fn packet_samples(capacity: usize, channels: usize) -> Result<usize> {
    anyhow::ensure!(channels > 0, "音频包没有声道");
    let samples = capacity.checked_mul(channels).context("音频包大小溢出")?;
    anyhow::ensure!(samples <= MAX_PACKET_SAMPLES, "音频包超过转换缓冲区上限");
    Ok(samples)
}

pub(crate) fn copy_audio_packet<'a>(
    buffer: &'a mut Option<SampleBuffer<f32>>,
    audio: AudioBufferRef<'_>,
) -> Result<&'a [f32]> {
    let required = packet_samples(audio.capacity(), audio.spec().channels.count())?;
    // Packet frame counts/channel layouts may grow after the first packet. Reusing only the
    // first packet's allocation makes copy_interleaved_ref assert, aborting release builds.
    if buffer.as_ref().is_none_or(|slot| slot.capacity() < required) {
        *buffer = Some(SampleBuffer::new(audio.capacity() as u64, *audio.spec()));
    }
    let slot = buffer.as_mut().context("音频转换缓冲区不可用")?;
    slot.copy_interleaved_ref(audio);
    Ok(slot.samples())
}

fn known_sample_rate(rate: Option<u32>) -> Option<u32> {
    rate.filter(|rate| *rate > 0)
}

fn track_duration(params: &symphonia::core::codecs::CodecParameters) -> Option<f64> {
    params
        .n_frames
        .zip(known_sample_rate(params.sample_rate))
        .map(|(frames, rate)| frames as f64 / rate as f64)
}

/// What importing needs from a file's header: how long it is, and whether it
/// has sound this engine decodes.
pub struct Probe {
    pub duration: Option<f64>,
    pub audio: bool,
}

/// 只读容器头拿总时长，不解 PCM、不重采样。
///
/// 分析窗要从 15% 处起跳，必须先知道全曲多长。旧实现为此先解 50ms 再 sinc，
/// 等于每首歌多打开一次解码器。时长在 Xing/容器头里，probe 就够了。
///
/// A file with no audio track, or one no decoder here reads, is still told:
/// its length is then the longest track's (the picture's) by the container's
/// clock, and `audio` is false — unless the system's decoders read its sound
/// (`system_sound`), which every reader then reads from a WAV of it.
pub fn probe(path: &Path) -> Result<Probe> {
    let builtin = probe_builtin(path);
    if let Ok((probe, true)) = &builtin {
        if probe.audio {
            return builtin.map(|(probe, _)| probe);
        }
    }
    if let Some(seconds) = crate::system_sound::readable(path) {
        let duration = builtin.as_ref().ok().and_then(|(probe, _)| probe.duration);
        return Ok(Probe { duration: duration.or(Some(seconds)), audio: true });
    }
    builtin.map(|(probe, _)| probe)
}

/// Whether symphonia reads the sound of `path`, and can be trusted to.
pub(crate) fn builtin_reads(path: &Path) -> bool {
    matches!(probe_builtin(path), Ok((Probe { audio: true, .. }, true)))
}

/// PCM wider than 16 bits in MP4 or MOV: symphonia reads big-endian 24-bit
/// and float samples there as little-endian (it never looks at `enda`), and
/// cannot tell which it has, so none of it is trusted while the system's
/// decoders can read it instead (`system_sound`).
fn trusted(path: &Path, codec: symphonia::core::codecs::CodecType) -> bool {
    use symphonia::core::codecs::*;
    let isomp4 = path
        .extension()
        .map(|e| e.to_string_lossy().to_ascii_lowercase())
        .is_some_and(|e| matches!(e.as_str(), "mp4" | "m4v" | "m4a" | "mov"));
    !(isomp4
        && [
            CODEC_TYPE_PCM_S24LE,
            CODEC_TYPE_PCM_S24BE,
            CODEC_TYPE_PCM_U24LE,
            CODEC_TYPE_PCM_U24BE,
            CODEC_TYPE_PCM_S32LE,
            CODEC_TYPE_PCM_S32BE,
            CODEC_TYPE_PCM_U32LE,
            CODEC_TYPE_PCM_U32BE,
            CODEC_TYPE_PCM_F32LE,
            CODEC_TYPE_PCM_F32BE,
            CODEC_TYPE_PCM_F64LE,
            CODEC_TYPE_PCM_F64BE,
        ]
        .contains(&codec))
}

/// `probe` by symphonia alone, and whether its decoding of the track is trusted.
fn probe_builtin(path: &Path) -> Result<(Probe, bool)> {
    let file = File::open(path).with_context(|| format!("打开音频失败：{}", path.display()))?;
    let stream = MediaSourceStream::new(Box::new(file), Default::default());
    let mut hint = Hint::new();
    if let Some(ext) = path.extension().and_then(|e| e.to_str()) {
        hint.with_extension(ext);
    }
    let probed = symphonia::default::get_probe()
        .format(
            &hint,
            stream,
            &FormatOptions {
                enable_gapless: true,
                ..Default::default()
            },
            &MetadataOptions::default(),
        )
        .with_context(|| format!("无法识别音频格式：{}", path.display()))?;
    let tracks = probed.format.tracks();
    // The track every decode here takes, and only if it can be decoded.
    let audio = tracks
        .iter()
        .find(|track| track.codec_params.codec != CODEC_TYPE_NULL)
        .filter(|track| {
            symphonia::default::get_codecs()
                .make(&track.codec_params, &DecoderOptions::default())
                .is_ok()
        });
    let clock = tracks
        .iter()
        .filter_map(|track| {
            let params = &track.codec_params;
            let time = params.time_base?.calc_time(params.n_frames?);
            Some(time.seconds as f64 + time.frac)
        })
        .filter(|seconds| seconds.is_finite() && *seconds > 0.)
        .reduce(f64::max);
    let trusted = audio.is_none_or(|track| trusted(path, track.codec_params.codec));
    Ok((
        Probe {
            duration: audio.and_then(|track| track_duration(&track.codec_params)).or(clock),
            audio: audio.is_some(),
        },
        trusted,
    ))
}

#[derive(Debug)]
pub struct DecodedAudio {
    /// 单声道 f32
    pub samples: Vec<f32>,
    pub sample_rate: u32,
    /// 源文件的完整时长（秒），可能比 `samples` 覆盖的长（截取分析时）
    pub duration: Option<f64>,
    pub channels: usize,
    pub source_sample_rate: u32,
}

/// 解码整轨或前 `max_seconds` 秒，重采样到 `target_sr`，混成单声道。
pub fn decode_audio(path: &Path, target_sr: u32, max_seconds: Option<f64>) -> Result<DecodedAudio> {
    decode_audio_from(path, target_sr, max_seconds, 0.0)
}

/// 展示波形只需要峰值包络，不需要 BPM/Key 所要求的带限重采样。保留源采样率可以
/// 省掉整轨 32-tap sinc（4 分钟 MP3 在 M2 上约 7 秒），也是装轨即时显示的快路径。
pub fn decode_audio_native(path: &Path, max_seconds: Option<f64>) -> Result<DecodedAudio> {
    decode_audio_inner(path, None, max_seconds, 0.0)
}

/// Decode the same native-rate PCM as [`decode_audio_native`], but let an optional visual owner
/// abandon the scan between compressed packets. A completed value is byte-for-byte the ordinary
/// path; cancellation never publishes partial PCM.
pub fn decode_audio_native_cancellable(
    path: &Path,
    max_seconds: Option<f64>,
    cancelled: &(dyn Fn() -> bool + Sync),
) -> Result<Option<DecodedAudio>> {
    decode_audio_inner_cancellable(path, None, max_seconds, 0.0, cancelled)
}

/// 带起始偏移的解码。
///
/// 分析窗从曲子 15% 处开始（跳过 intro 的静音铺垫），所以需要 seek。
pub fn decode_audio_from(
    path: &Path,
    target_sr: u32,
    max_seconds: Option<f64>,
    offset: f64,
) -> Result<DecodedAudio> {
    decode_audio_inner(path, Some(target_sr), max_seconds, offset)
}

/// 与 [`decode_audio_from`] 完全相同，但允许后台分析在压缩包边界和重采样循环中
/// 协作取消。返回 `Ok(None)` 表示用户取消；不会把不完整 PCM 当成解码失败。
pub fn decode_audio_from_cancellable(
    path: &Path,
    target_sr: u32,
    max_seconds: Option<f64>,
    offset: f64,
    cancelled: &(dyn Fn() -> bool + Sync),
) -> Result<Option<DecodedAudio>> {
    decode_audio_inner_cancellable(path, Some(target_sr), max_seconds, offset, cancelled)
}

fn decode_audio_inner(
    path: &Path,
    target_sr: Option<u32>,
    max_seconds: Option<f64>,
    offset: f64,
) -> Result<DecodedAudio> {
    decode_audio_inner_cancellable(path, target_sr, max_seconds, offset, &|| false)?
        .context("音频解码被取消")
}

fn decode_audio_inner_cancellable(
    path: &Path,
    target_sr: Option<u32>,
    max_seconds: Option<f64>,
    offset: f64,
    cancelled: &(dyn Fn() -> bool + Sync),
) -> Result<Option<DecodedAudio>> {
    if cancelled() {
        return Ok(None);
    }
    anyhow::ensure!(offset.is_finite() && offset >= 0.0, "音频起始时间无效");
    anyhow::ensure!(
        max_seconds.is_none_or(|seconds| seconds.is_finite() && seconds >= 0.0),
        "音频截取时长无效"
    );
    // What symphonia cannot read is read from the WAV the system made of it.
    let source = crate::system_sound::source(path);
    let file = File::open(&source).with_context(|| format!("打开音频失败：{}", path.display()))?;
    let stream = MediaSourceStream::new(Box::new(file), Default::default());

    let mut hint = Hint::new();
    if let Some(ext) = source.extension().and_then(|e| e.to_str()) {
        hint.with_extension(ext);
    }
    let probed = symphonia::default::get_probe()
        .format(
            &hint,
            stream,
            &FormatOptions {
                enable_gapless: true,
                ..Default::default()
            },
            &MetadataOptions::default(),
        )
        .with_context(|| format!("无法识别音频格式：{}", path.display()))?;
    let mut format = probed.format;

    let track = format
        .tracks()
        .iter()
        .find(|track| track.codec_params.codec != CODEC_TYPE_NULL)
        .context("文件里没有可解码的音轨")?;
    let track_id = track.id;
    let params = track.codec_params.clone();
    // 部分 FFmpeg 生成的 AAC（实际 96 kHz）在 MP4 codec params 里会暂时报 0 Hz，
    // 真正解出首包后 `SignalSpec::rate` 才是正确值。0 不能参与时长或重采样：
    // target / 0 会变成 inf，随后 Vec 按 usize::MAX 预分配并以 capacity overflow panic。
    let mut source_sr = known_sample_rate(params.sample_rate).unwrap_or(DEFAULT_SR);
    let channels = params.channels.map(|c| c.count()).unwrap_or(1).max(1);
    let duration = track_duration(&params);

    let mut decoder = symphonia::default::get_codecs()
        .make(&params, &DecoderOptions::default())
        .context("没有可用的解码器")?;

    // Seconds decoded before `offset` that are not part of the result: what a
    // seek lands short of the asked time (it stops at a sync point), or all of
    // it when the seek fails. Kept, they would shift every position of the
    // block by that much.
    let mut skip_seconds = 0.0;
    if offset > 0.0 {
        // seek 失败不是致命的（有些容器没有索引）——退回从头解码并丢掉 offset 之前的部分。
        match format.seek(
            symphonia::core::formats::SeekMode::Accurate,
            symphonia::core::formats::SeekTo::Time {
                time: symphonia::core::units::Time::from(offset),
                track_id: Some(track_id),
            },
        ) {
            Ok(seeked) => {
                let early = seeked.required_ts.saturating_sub(seeked.actual_ts);
                skip_seconds = match (params.time_base, known_sample_rate(params.sample_rate)) {
                    (Some(base), _) => {
                        let t = base.calc_time(early);
                        t.seconds as f64 + t.frac
                    }
                    (None, Some(rate)) => early as f64 / rate as f64,
                    (None, None) => 0.0,
                };
            }
            Err(err) => {
                tracing::debug!("跳转到 {offset}s 失败，改从头解码：{err}");
                skip_seconds = offset;
            }
        }
        decoder.reset();
    }
    let mut skip_frames: Option<usize> = None;

    let mut mono: Vec<f32> = Vec::new();
    let mut buffer: Option<SampleBuffer<f32>> = None;
    let mut decoded_samples = 0usize;

    loop {
        // Packet boundaries are codec-defined and normally a few milliseconds apart. This keeps
        // a cold preview decoder pre-emptible without adding a branch to the audio callback.
        if cancelled() {
            return Ok(None);
        }
        let packet = match format.next_packet() {
            Ok(packet) => packet,
            // 正常读到结尾
            Err(symphonia::core::errors::Error::IoError(err))
                if err.kind() == std::io::ErrorKind::UnexpectedEof =>
            {
                break
            }
            Err(symphonia::core::errors::Error::ResetRequired) => break,
            Err(err) => {
                tracing::debug!("读取音频包结束：{err}");
                break;
            }
        };
        if packet.track_id() != track_id {
            continue;
        }
        let audio = match decoder.decode(&packet) {
            Ok(audio) => audio,
            // 单个坏包不该让整首歌分析失败
            Err(symphonia::core::errors::Error::DecodeError(err)) => {
                tracing::debug!("跳过损坏的音频包：{err}");
                continue;
            }
            Err(err) => {
                tracing::debug!("解码结束：{err}");
                break;
            }
        };
        let spec = *audio.spec();
        // codec params 缺失/报 0 时，以解码器首包的真实采样率为准。wanted 的上限也
        // 必须用这份值算，否则 96 kHz 素材会只截到预期时长的约四分之一。
        if spec.rate > 0 {
            source_sr = spec.rate;
        }
        let ch = spec.channels.count().max(1);
        let mut interleaved = copy_audio_packet(&mut buffer, audio)?;
        // Counted in frames at the first packet's real rate.
        let skip = skip_frames.get_or_insert_with(|| (skip_seconds * source_sr as f64).round() as usize);
        if *skip > 0 {
            let dropped = (*skip).min(interleaved.len() / ch);
            *skip -= dropped;
            interleaved = &interleaved[dropped * ch..];
            if interleaved.is_empty() {
                continue;
            }
        }
        decoded_samples = decoded_samples.saturating_add(interleaved.len());

        // 交错样本混成单声道。
        //
        // **除以 √n 而不是 n**：ffmpeg 的 `-ac 1` 用的是能量守恒的 -3dB 声像律
        // （每声道 1/√2），不是简单平均。一开始按平均写，RMS 比 Python 版
        // 稳定低 2.97 dB，能量分级整片掉一档——12 首里 11 首差 1。
        // 这条差异是常数增益，对 BPM/调号无影响（那两条都先按峰值归一），
        // 但 energy / rms_db / peak_db 是直接进曲库的字段，必须对齐。
        let gain = 1.0 / (ch as f32).sqrt();
        mono.try_reserve(interleaved.len() / ch).context("无法分配分析 PCM 缓冲区")?;
        for frame in interleaved.chunks(ch) {
            mono.push(frame.iter().sum::<f32>() * gain);
        }
        let wanted_source_samples =
            max_seconds.map(|secs| (((secs + 1.0) * source_sr as f64) as usize).saturating_mul(ch));
        if wanted_source_samples.is_some_and(|wanted| decoded_samples >= wanted) {
            break;
        }
    }

    if mono.is_empty() {
        bail!("解码结果为空（文件可能没有音轨）");
    }
    // 极少数损坏文件会解出 nan/inf，后面的 FFT 会被整片污染，这里直接清零
    for (index, sample) in mono.iter_mut().enumerate() {
        if index % 16_384 == 0 && cancelled() {
            return Ok(None);
        }
        if !sample.is_finite() {
            *sample = 0.0;
        }
    }

    let output_sr = target_sr.filter(|rate| *rate > 0).unwrap_or(source_sr);
    let samples = if source_sr == output_sr {
        mono
    } else {
        match resample_mono_cancellable(&mono, source_sr, output_sr, cancelled) {
            Some(samples) => samples,
            None => return Ok(None),
        }
    };
    let samples = match max_seconds {
        Some(secs) => {
            let limit = (secs * output_sr as f64) as usize;
            samples.into_iter().take(limit).collect()
        }
        None => samples,
    };

    if cancelled() {
        return Ok(None);
    }
    Ok(Some(DecodedAudio {
        samples,
        sample_rate: output_sr,
        duration,
        channels,
        source_sample_rate: source_sr,
    }))
}

/// 加窗 sinc 重采样（Blackman 窗，16 taps）。
///
/// 一开始用的是线性插值，那等价于一个很钝的低通：44.1k→22.05k 时会把高频
/// 大幅衰减，起音包络的形状跟着变，BPM 的倍频判定就容易和 Python 版分道扬镳。
///
/// 采样率是整数比，分数相位会周期性重复。例如 44.1k→16k 只有 160 种相位。
/// 旧实现却为整首歌的每一个输出样本重复计算 32 次 sin/cos；四分钟就是上亿次。
/// 这里把完全相同的 Blackman-sinc 权重按采样率对预计算并复用，逐样本只剩 32 项
/// 点积。滤波器、tap 数与截止频率不变，不用降低频谱质量换速度。
const RESAMPLE_TAPS: i64 = 16;
const RESAMPLE_KERNEL_WIDTH: usize = (RESAMPLE_TAPS as usize) * 2;

struct SincKernel {
    phase_count: usize,
    /// Integer source frames advanced after every output sample.
    base_step: usize,
    /// Fractional rational phase advanced after every output sample.
    phase_step: usize,
    weights: Vec<f64>,
}

static SINC_KERNELS: OnceLock<Mutex<HashMap<(u32, u32), Arc<SincKernel>>>> = OnceLock::new();

fn greatest_common_divisor(mut left: u32, mut right: u32) -> u32 {
    while right != 0 {
        (left, right) = (right, left % right);
    }
    left.max(1)
}

fn build_sinc_kernel(from_sr: u32, to_sr: u32) -> SincKernel {
    let gcd = greatest_common_divisor(from_sr, to_sr);
    let phase_count = (to_sr / gcd) as usize;
    let cutoff = (to_sr as f64 / from_sr as f64).min(1.0);
    let mut weights = Vec::with_capacity(phase_count * RESAMPLE_KERNEL_WIDTH);

    for phase in 0..phase_count {
        let fraction = phase as f64 / phase_count as f64;
        let start = weights.len();
        let mut sum = 0.0;
        for offset in -RESAMPLE_TAPS + 1..=RESAMPLE_TAPS {
            let distance = offset as f64 - fraction;
            let x = std::f64::consts::PI * distance * cutoff;
            let sinc = if x.abs() < 1e-9 {
                cutoff
            } else {
                cutoff * x.sin() / x
            };
            let t = (distance / RESAMPLE_TAPS as f64 + 1.0) / 2.0;
            let window = 0.42 - 0.5 * (2.0 * std::f64::consts::PI * t).cos()
                + 0.08 * (4.0 * std::f64::consts::PI * t).cos();
            let weight = sinc * window;
            weights.push(weight);
            sum += weight;
        }
        if sum.abs() > 1e-12 {
            for weight in &mut weights[start..] {
                *weight /= sum;
            }
        }
    }

    let reduced_from = (from_sr / gcd) as usize;
    SincKernel {
        phase_count,
        base_step: reduced_from / phase_count,
        phase_step: reduced_from % phase_count,
        weights,
    }
}

fn sinc_kernel(from_sr: u32, to_sr: u32) -> Arc<SincKernel> {
    let kernels = SINC_KERNELS.get_or_init(|| Mutex::new(HashMap::new()));
    if let Some(kernel) = kernels
        .lock()
        .expect("sinc kernel cache")
        .get(&(from_sr, to_sr))
        .cloned()
    {
        return kernel;
    }
    let built = Arc::new(build_sinc_kernel(from_sr, to_sr));
    let mut cache = kernels.lock().expect("sinc kernel cache");
    Arc::clone(cache.entry((from_sr, to_sr)).or_insert(built))
}

/// 用同一条缓存 polyphase sinc 把 mono PCM 转到目标采样率。
///
/// 截止频率按比例收紧到新的奈奎斯特频率，避免降采样混叠。源/目标采样率约分后，
/// `base_step + phase_step` 递推的正是 `floor(i × from / to)` 及其余数；热循环不再为
/// 每个输出样本执行一次 `u128` 乘除和取模，结果仍与逐样本坐标公式一致。
/// 采样率必须非零。
pub fn resample_mono(input: &[f32], from_sr: u32, to_sr: u32) -> Vec<f32> {
    resample_mono_cancellable(input, from_sr, to_sr, &|| false).unwrap_or_default()
}

/// Exact polyphase sinc resampling with cooperative cancellation for optional UI assets.
/// Checkpoints do not alter phase accumulation, so every completed output is identical to
/// [`resample_mono`].
pub fn resample_mono_cancellable(
    input: &[f32],
    from_sr: u32,
    to_sr: u32,
    cancelled: &(dyn Fn() -> bool + Sync),
) -> Option<Vec<f32>> {
    assert!(from_sr > 0 && to_sr > 0, "重采样率必须非零");
    if cancelled() {
        return None;
    }
    if input.is_empty() || from_sr == to_sr {
        return Some(input.to_vec());
    }
    let kernel = sinc_kernel(from_sr, to_sr);
    let out_len = ((input.len() as u128 * to_sr as u128) / from_sr as u128) as usize;
    let last = input.len() as i64 - 1;
    let mut output = Vec::with_capacity(out_len);
    let mut base = 0usize;
    let mut phase = 0usize;

    for output_index in 0..out_len {
        if output_index % 2_048 == 0 && cancelled() {
            return None;
        }
        let weights =
            &kernel.weights[phase * RESAMPLE_KERNEL_WIDTH..(phase + 1) * RESAMPLE_KERNEL_WIDTH];
        let first = base as i64 - RESAMPLE_TAPS + 1;
        let mut value = 0.0;
        if first >= 0 && first + RESAMPLE_KERNEL_WIDTH as i64 <= input.len() as i64 {
            for (&sample, &weight) in input[first as usize..first as usize + RESAMPLE_KERNEL_WIDTH]
                .iter()
                .zip(weights)
            {
                value += sample as f64 * weight;
            }
        } else {
            for (offset, &weight) in weights.iter().enumerate() {
                let source = (first + offset as i64).clamp(0, last) as usize;
                value += input[source] as f64 * weight;
            }
        }
        output.push(value as f32);

        base += kernel.base_step;
        phase += kernel.phase_step;
        if phase >= kernel.phase_count {
            phase -= kernel.phase_count;
            base += 1;
        }
    }
    if cancelled() {
        None
    } else {
        Some(output)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn conversion_grows_for_larger_packets_and_channel_layouts() {
        use std::borrow::Cow;
        use symphonia::core::audio::{AudioBuffer, Channels, Signal, SignalSpec};
        let mut conversion = None;
        for (frames, channels) in [(2, Channels::FRONT_LEFT), (16, Channels::FRONT_LEFT),
            (16, Channels::FRONT_LEFT | Channels::FRONT_RIGHT), (1, Channels::FRONT_LEFT)] {
            let mut audio = AudioBuffer::<f32>::new(frames, SignalSpec::new(48_000, channels));
            audio.render_reserved(None);
            for channel in 0..channels.count() {
                audio.chan_mut(channel).fill((channel + 1) as f32);
            }
            let samples = copy_audio_packet(&mut conversion, AudioBufferRef::F32(Cow::Borrowed(&audio))).unwrap();
            assert_eq!(samples.len(), frames as usize * channels.count());
            for frame in samples.chunks_exact(channels.count()) {
                for (channel, sample) in frame.iter().enumerate() {
                    assert_eq!(*sample, (channel + 1) as f32);
                }
            }
        }
    }

    #[test]
    fn invalid_packet_allocations_and_times_return_errors() {
        assert!(packet_samples(1, 0).is_err());
        assert!(packet_samples(usize::MAX, 2).is_err());
        assert!(packet_samples(MAX_PACKET_SAMPLES + 1, 1).is_err());
        for seconds in [f64::NAN, f64::INFINITY, -1.0] {
            let error = decode_audio_from(Path::new("/must-not-open.wav"), DEFAULT_SR, Some(seconds), 0.0).unwrap_err();
            assert!(error.to_string().contains("时长无效"));
            let error = decode_audio_from(Path::new("/must-not-open.wav"), DEFAULT_SR, None, seconds).unwrap_err();
            assert!(error.to_string().contains("起始时间无效"));
        }
    }

    fn reference_resample(input: &[f32], from_sr: u32, to_sr: u32) -> Vec<f32> {
        if input.is_empty() || from_sr == to_sr {
            return input.to_vec();
        }
        let ratio = to_sr as f64 / from_sr as f64;
        let cutoff = ratio.min(1.0);
        let out_len = ((input.len() as f64) * ratio).floor() as usize;
        let last = input.len() as i64 - 1;
        (0..out_len)
            .map(|index| {
                let center = index as f64 / ratio;
                let base = center.floor() as i64;
                let mut value = 0.0;
                let mut weight_sum = 0.0;
                for offset in -RESAMPLE_TAPS + 1..=RESAMPLE_TAPS {
                    let source = (base + offset).clamp(0, last) as usize;
                    let distance = (base + offset) as f64 - center;
                    let x = std::f64::consts::PI * distance * cutoff;
                    let sinc = if x.abs() < 1e-9 {
                        cutoff
                    } else {
                        cutoff * x.sin() / x
                    };
                    let t = (distance / RESAMPLE_TAPS as f64 + 1.0) / 2.0;
                    let window = 0.42 - 0.5 * (2.0 * std::f64::consts::PI * t).cos()
                        + 0.08 * (4.0 * std::f64::consts::PI * t).cos();
                    let weight = sinc * window;
                    value += input[source] as f64 * weight;
                    weight_sum += weight;
                }
                (value / weight_sum) as f32
            })
            .collect()
    }

    #[test]
    fn phase_accumulated_sinc_matches_the_original_per_sample_kernel() {
        let input: Vec<f32> = (0..10_003)
            .map(|index| {
                let time = index as f64 / 44_100.0;
                ((time * 440.0 * std::f64::consts::TAU).sin()
                    + 0.31 * (time * 3_700.0 * std::f64::consts::TAU).sin()) as f32
            })
            .collect();
        for (from_sr, to_sr) in [
            (44_100, 16_000),
            (48_000, 16_000),
            (44_100, 22_050),
            (16_000, 44_100),
        ] {
            let expected = reference_resample(&input, from_sr, to_sr);
            let actual = resample_mono(&input, from_sr, to_sr);
            assert_eq!(actual.len(), expected.len());
            let max_error = actual
                .iter()
                .zip(expected)
                .map(|(left, right)| (left - right).abs())
                .fold(0.0f32, f32::max);
            assert!(max_error < 1e-5, "{from_sr}→{to_sr} 最大误差 {max_error}");
        }
    }

    #[test]
    fn zero_container_sample_rates_fall_back_instead_of_overflowing() {
        assert_eq!(known_sample_rate(Some(0)), None);
        let rate = known_sample_rate(Some(0)).unwrap_or(DEFAULT_SR);
        let out = resample_mono(&[0.0, 1.0, 0.0], rate, DEFAULT_SR);
        assert_eq!(out, vec![0.0, 1.0, 0.0]);
    }

    #[test]
    fn resampling_halves_the_length_when_halving_the_rate() {
        let input: Vec<f32> = (0..1000).map(|i| i as f32).collect();
        let out = resample_mono(&input, 44100, 22050);
        assert!((out.len() as i64 - 500).abs() <= 1, "长度 {}", out.len());
    }

    #[test]
    fn resampling_preserves_a_ramp_shape() {
        let input: Vec<f32> = (0..200).map(|i| i as f32).collect();
        let out = resample_mono(&input, 100, 50);
        // 线性斜坡降采样后仍是线性斜坡，步长翻倍。
        // 只看中段：sinc 核在两端会被截断+夹取，边缘几个样本必然有过渡，
        // 这是加窗 sinc 的固有性质，不是 bug。
        for i in 20..80 {
            let value = out[i];
            assert!(
                (value - (i as f32 * 2.0)).abs() < 0.2,
                "第 {i} 个是 {value}，期望 {}",
                i as f32 * 2.0
            );
        }
    }

    #[test]
    fn sinc_resampling_keeps_a_tone_at_full_amplitude() {
        // 线性插值会把接近奈奎斯特的分量压掉一大截（那正是 RMS 掉 3dB 的元凶之一）；
        // 加窗 sinc 在通带内应当基本无损
        let from = 44100.0;
        let freq = 2000.0;
        let input: Vec<f32> = (0..44100)
            .map(|i| (2.0 * std::f64::consts::PI * freq * i as f64 / from).sin() as f32)
            .collect();
        let out = resample_mono(&input, 44100, 22050);
        let mid = &out[1000..out.len() - 1000];
        let peak = mid.iter().fold(0.0f32, |acc, s| acc.max(s.abs()));
        assert!(peak > 0.97, "通带内峰值被压到 {peak}");
    }

    #[test]
    fn streamed_resampling_is_the_whole_resampled_sample_for_sample() {
        let input: Vec<f32> = (0..50_000).map(|i| (i as f32 * 0.013).sin() * 0.7 + ((i * 7919) % 101) as f32 / 300.).collect();
        for (from, to) in [(48_000, 8_000), (44_100, 22_050), (48_000, 22_050), (44_100, 8_000), (8_000, 8_000)] {
            let whole = resample_mono(&input, from, to);
            for piece in [1, 7, 1024, 4096, 60_000] {
                let mut stream = StreamResampler::new(from, to);
                let mut out = Vec::new();
                for chunk in input.chunks(piece) {
                    stream.push(chunk, &mut out);
                }
                assert_eq!(stream.finish(&mut out), whole.len());
                assert!(out.iter().zip(&whole).all(|(a, b)| a.to_bits() == b.to_bits()), "{from}→{to} in {piece}s");
                assert_eq!(out.len(), whole.len());
            }
        }
    }

    #[test]
    fn same_rate_is_a_passthrough() {
        let input: Vec<f32> = vec![1.0, 2.0, 3.0];
        assert_eq!(resample_mono(&input, 22050, 22050), input);
    }

    #[test]
    fn cancellable_resampler_is_exact_when_allowed_and_stops_when_requested() {
        let input: Vec<f32> = (0..48_000)
            .map(|index| ((index as f64 * 0.031).sin() * 0.8) as f32)
            .collect();
        let expected = resample_mono(&input, 48_000, 16_000);
        let actual = resample_mono_cancellable(&input, 48_000, 16_000, &|| false)
            .expect("healthy output keeps optional resampling admitted");
        assert_eq!(actual, expected);

        let checks = std::sync::atomic::AtomicUsize::new(0);
        let cancelled = resample_mono_cancellable(&input, 48_000, 16_000, &|| {
            checks.fetch_add(1, std::sync::atomic::Ordering::Relaxed) >= 2
        });
        assert!(cancelled.is_none());
    }

    #[test]
    fn native_decoder_can_yield_before_touching_the_file() {
        let result = decode_audio_native_cancellable(
            Path::new("/this/path/must/not/be-opened-when-cancelled.wav"),
            None,
            &|| true,
        )
        .unwrap();
        assert!(result.is_none());
    }

    #[test]
    fn missing_file_reports_a_useful_error() {
        let err = decode_audio(Path::new("/definitely/not/here.mp3"), DEFAULT_SR, None)
            .unwrap_err()
            .to_string();
        assert!(err.contains("打开音频失败"), "{err}");
    }

    fn write_silence_wav(path: &Path, sample_rate: u32, frames: u32) {
        let data_bytes = frames * 2;
        let mut bytes = Vec::with_capacity(44 + data_bytes as usize);
        bytes.extend(b"RIFF");
        bytes.extend(&(36 + data_bytes).to_le_bytes());
        bytes.extend(b"WAVEfmt ");
        bytes.extend(&16u32.to_le_bytes());
        bytes.extend(&1u16.to_le_bytes());
        bytes.extend(&1u16.to_le_bytes());
        bytes.extend(&sample_rate.to_le_bytes());
        bytes.extend(&(sample_rate * 2).to_le_bytes());
        bytes.extend(&2u16.to_le_bytes());
        bytes.extend(&16u16.to_le_bytes());
        bytes.extend(b"data");
        bytes.extend(&data_bytes.to_le_bytes());
        bytes.resize(bytes.len() + data_bytes as usize, 0);
        std::fs::write(path, bytes).unwrap();
    }

    #[test]
    fn streaming_decode_preserves_packet_phase_and_cancels_before_io() {
        assert!(stream_mono(Path::new("/must-not-open.wav"),22050,&||true,|_|panic!("canceled callback")).unwrap().is_none());
        let path=std::env::temp_dir().join(format!("kdj-stream-phase-{}.wav",std::process::id()));
        struct Cleanup(std::path::PathBuf);
        impl Drop for Cleanup {fn drop(&mut self){let _=std::fs::remove_file(&self.0);}}
        let _cleanup=Cleanup(path.clone());
        write_silence_wav(&path,44100,44100);
        let mut wav=std::fs::read(&path).unwrap();
        for (i,pair) in wav[44..].chunks_mut(2).enumerate(){
            let value=((i as f64*0.067).sin()*28000.) as i16;pair.copy_from_slice(&value.to_le_bytes());
        }
        std::fs::write(&path,wav).unwrap();
        let expected=decode_audio(&path,22050,None).unwrap();
        let mut actual=vec![];let mut largest=0;
        let duration=stream_mono(&path,22050,&||false,|packet|{largest=largest.max(packet.len());actual.extend_from_slice(packet);}).unwrap().unwrap();
        assert!((duration-1.).abs()<1./22050.);assert!(largest<22050/4);
        assert_eq!(actual.len(),expected.samples.len());
        let error=actual.iter().zip(&expected.samples).map(|(a,b)|(a-b).abs()).fold(0.,f32::max);
        assert!(error<1e-5,"{error}");
    }

    #[test]
    fn probe_reads_the_header_without_decoding_pcm() {
        let path =
            std::env::temp_dir().join(format!("kdj-probe-duration-{}.wav", std::process::id()));
        write_silence_wav(&path, 22_050, 22_050 * 8);
        let probed = probe(&path).unwrap();
        assert!(probed.audio);
        let duration = probed.duration.expect("wav 头应有时长");
        assert!(
            (duration - 8.0).abs() < 0.02,
            "probe 时长 {duration}，期望 8s"
        );
        let _ = std::fs::remove_file(&path);
    }
}

/// Bounded, gapless mono decode. The sinc phase and its left/right context survive packets.
/// Only a codec packet and the resampling kernel's overlap remain resident.
pub fn stream_mono(
    path: &Path,
    target_sr: u32,
    cancelled: &(dyn Fn() -> bool + Sync),
    mut consume: impl FnMut(&[f32]),
) -> Result<Option<f64>> {
    anyhow::ensure!(target_sr > 0, "采样率无效");
    let mut mono = Vec::new();
    let mut resampler: Option<StreamResampler> = None;
    let mut output = Vec::new();
    let streamed = stream_frames(path, cancelled, |frames, channels, rate| {
        let resampler = resampler.get_or_insert_with(|| StreamResampler::new(rate, target_sr));
        mono.clear();
        frames_to_mono(frames, channels, &mut mono);
        output.clear();
        resampler.push(&mono, &mut output);
        consume(&output);
        true
    })?;
    if streamed.is_none() {
        return Ok(None);
    }
    let resampler = resampler.context("解码结果为空")?;
    output.clear();
    let emitted = resampler.finish(&mut output);
    consume(&output);
    Ok(Some(emitted as f64 / target_sr as f64))
}

/// A packet's channel sums as the analyses' mono: −3 dB a channel pair like
/// ffmpeg's `-ac 1` (see [`decode_audio_from`]), what is not a number silent.
pub(crate) fn frames_to_mono(sums: &[f32], channels: &[(usize, usize)], out: &mut Vec<f32>) {
    let mut from = 0;
    for &(to, ch) in channels {
        let gain = (ch as f32).sqrt();
        out.extend(sums[from..to].iter().map(|&v| {
            let v = v / gain;
            if v.is_finite() { v } else { 0. }
        }));
        from = to;
    }
}

/// One decode of the file's first audio track, the way every analysis here
/// reads it: per packet the sum of each frame's channels (unscaled), as
/// `(end, channels)` runs over them, and the track's rate. A damaged packet
/// is passed over, a read error ends the track; `consume` returning false,
/// or `cancelled`, stops it (None).
pub(crate) fn stream_frames(
    path: &Path,
    cancelled: &(dyn Fn() -> bool + Sync),
    mut consume: impl FnMut(&[f32], &[(usize, usize)], u32) -> bool,
) -> Result<Option<()>> {
    use symphonia::core::errors::Error;
    if cancelled() {
        return Ok(None);
    }
    // What symphonia cannot read is read from the WAV the system made of it.
    let source = crate::system_sound::source(path);
    let input = MediaSourceStream::new(
        Box::new(File::open(&source).with_context(|| format!("打开音频失败：{}", path.display()))?),
        Default::default(),
    );
    let mut hint = Hint::new();
    if let Some(ext) = source.extension().and_then(|s| s.to_str()) {
        hint.with_extension(ext);
    }
    let probe = symphonia::default::get_probe()
        .format(&hint, input, &FormatOptions { enable_gapless: true, ..Default::default() }, &MetadataOptions::default())
        .with_context(|| format!("无法识别音频格式：{}", path.display()))?;
    let mut format = probe.format;
    let track = format.tracks().iter().find(|t| t.codec_params.codec != CODEC_TYPE_NULL).context("没有音轨")?;
    let id = track.id;
    let mut decoder = symphonia::default::get_codecs().make(&track.codec_params, &DecoderOptions::default())?;
    let mut rate = 0;
    let mut buffer: Option<SampleBuffer<f32>> = None;
    let mut sums = Vec::new();
    loop {
        if cancelled() {
            return Ok(None);
        }
        let packet = match format.next_packet() {
            Ok(p) => p,
            Err(Error::IoError(e)) if e.kind() == std::io::ErrorKind::UnexpectedEof => break,
            Err(Error::ResetRequired) => break,
            Err(e) => {
                tracing::debug!("读取音频包结束：{e}");
                break;
            }
        };
        if packet.track_id() != id {
            continue;
        }
        let audio = match decoder.decode(&packet) {
            Ok(audio) => audio,
            Err(Error::DecodeError(e)) => {
                tracing::debug!("跳过损坏的音频包：{e}");
                continue;
            }
            Err(e) => {
                tracing::debug!("解码结束：{e}");
                break;
            }
        };
        let spec = *audio.spec();
        // A rate of 0 would make endless columns and divide by zero.
        anyhow::ensure!(spec.rate > 0, "音轨采样率无效");
        if rate == 0 {
            rate = spec.rate;
        }
        anyhow::ensure!(rate == spec.rate, "音轨中途改变采样率");
        let channels = spec.channels.count().max(1);
        // Bounded: a malformed packet's size must not reach an allocation that aborts the app.
        let interleaved = copy_audio_packet(&mut buffer, audio)?;
        sums.clear();
        sums.extend(interleaved.chunks(channels).map(|f| f.iter().sum::<f32>()));
        if sums.is_empty() {
            continue;
        }
        if !consume(&sums, &[(sums.len(), channels)], rate) {
            return Ok(None);
        }
    }
    anyhow::ensure!(rate > 0, "解码结果为空（文件可能没有音轨）");
    Ok(Some(()))
}

/// [`resample_mono`] over input that comes in pieces: the output of the
/// pieces put together is that of the whole, sample for sample, while only
/// the kernel's overlap stays behind.
pub(crate) struct StreamResampler {
    kernel: Option<Arc<SincKernel>>,
    /// Input from absolute sample `origin` on.
    input: Vec<f32>,
    origin: usize,
    total: usize,
    from_sr: u32,
    to_sr: u32,
    base: usize,
    phase: usize,
    emitted: usize,
}

impl StreamResampler {
    pub(crate) fn new(from_sr: u32, to_sr: u32) -> Self {
        assert!(from_sr > 0 && to_sr > 0, "重采样率必须非零");
        Self {
            kernel: (from_sr != to_sr).then(|| sinc_kernel(from_sr, to_sr)),
            input: Vec::new(),
            origin: 0,
            total: 0,
            from_sr,
            to_sr,
            base: 0,
            phase: 0,
            emitted: 0,
        }
    }
    /// What `input` lets out now, onto `out`.
    pub(crate) fn push(&mut self, input: &[f32], out: &mut Vec<f32>) {
        self.total += input.len();
        let Some(kernel) = self.kernel.clone() else {
            out.extend_from_slice(input);
            self.emitted += input.len();
            return;
        };
        self.input.extend_from_slice(input);
        self.run(&kernel, false, out);
    }
    /// The rest, the last samples held at the end; the samples let out in all.
    pub(crate) fn finish(mut self, out: &mut Vec<f32>) -> usize {
        if let Some(kernel) = self.kernel.clone() {
            self.run(&kernel, true, out);
        }
        self.emitted
    }
    fn run(&mut self, kernel: &SincKernel, end: bool, out: &mut Vec<f32>) {
        let limit = ((self.total as u128 * self.to_sr as u128) / self.from_sr as u128) as usize;
        let width = RESAMPLE_KERNEL_WIDTH as i64;
        let (total, origin) = (self.total as i64, self.origin as i64);
        while self.emitted < limit {
            let first = self.base as i64 - RESAMPLE_TAPS + 1;
            // Its right context has not come yet.
            if !end && first + width > total {
                break;
            }
            let weights = &kernel.weights[self.phase * RESAMPLE_KERNEL_WIDTH..(self.phase + 1) * RESAMPLE_KERNEL_WIDTH];
            let mut value = 0.0;
            if first >= 0 && first + width <= total {
                let at = (first - origin) as usize;
                for (&sample, &weight) in self.input[at..at + RESAMPLE_KERNEL_WIDTH].iter().zip(weights) {
                    value += sample as f64 * weight;
                }
            } else {
                for (offset, &weight) in weights.iter().enumerate() {
                    let source = (first + offset as i64).clamp(0, total - 1);
                    value += self.input[(source - origin) as usize] as f64 * weight;
                }
            }
            out.push(value as f32);
            self.emitted += 1;
            self.base += kernel.base_step;
            self.phase += kernel.phase_step;
            if self.phase >= kernel.phase_count {
                self.phase -= kernel.phase_count;
                self.base += 1;
            }
        }
        // Keep from the next output's first tap on (and the last sample, which the end repeats).
        let keep_from = (self.base as i64 - RESAMPLE_TAPS + 1).clamp(0, (total - 1).max(0)) as usize;
        let drop = keep_from.saturating_sub(self.origin).min(self.input.len());
        if drop > 0 {
            self.input.drain(..drop);
            self.origin += drop;
        }
    }
}
