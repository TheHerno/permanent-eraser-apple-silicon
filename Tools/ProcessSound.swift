// Recorta y baja el volumen de un AIFF. Uso: processsound <in> <out> <segundos> <gain>
import AVFoundation
import Foundation

let args = CommandLine.arguments
guard args.count >= 5,
      let targetSeconds = Double(args[3]),
      let gain = Float(args[4]) else {
    print("uso: processsound <in.aiff> <out.aiff> <segundos> <gain 0..1>"); exit(1)
}
let inURL = URL(fileURLWithPath: args[1])
let outURL = URL(fileURLWithPath: args[2])

let inFile = try AVAudioFile(forReading: inURL)
let format = inFile.processingFormat            // float32 no entrelazado
let sr = format.sampleRate
let targetFrames = min(inFile.length, AVAudioFramePosition(targetSeconds * sr))

guard let buf = AVAudioPCMBuffer(pcmFormat: format,
                                 frameCapacity: AVAudioFrameCount(targetFrames)) else { exit(1) }
try inFile.read(into: buf, frameCount: AVAudioFrameCount(targetFrames))

let n = Int(buf.frameLength)
let channels = Int(format.channelCount)
let fade = min(n, Int(0.25 * sr))               // fundido de salida de 250 ms

var peakBefore: Float = 0, peakAfter: Float = 0
if let ch = buf.floatChannelData {
    for c in 0..<channels {
        let p = ch[c]
        for i in 0..<n {
            peakBefore = max(peakBefore, abs(p[i]))
            var s = p[i] * gain
            if i >= n - fade {                  // rampa lineal 1→0 al final
                s *= Float(n - i) / Float(fade)
            }
            p[i] = s
            peakAfter = max(peakAfter, abs(s))
        }
    }
}

// Escribir como AIFF 16-bit big-endian (mismo formato que el original).
// IMPORTANTE: AVAudioFile finaliza el header (conteo de frames) en su deinit,
// por eso lo creamos dentro de una función: al retornar, se libera y el header
// queda escrito correctamente.
func writeAIFF(_ buf: AVAudioPCMBuffer, to url: URL, sampleRate: Double, channels: Int) throws {
    let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: sampleRate,
        AVNumberOfChannelsKey: channels,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsBigEndianKey: true,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsNonInterleaved: false
    ]
    let outFile = try AVAudioFile(forWriting: url, settings: settings,
                                  commonFormat: .pcmFormatFloat32, interleaved: false)
    try outFile.write(from: buf)
}
try writeAIFF(buf, to: outURL, sampleRate: sr, channels: channels)

print(String(format: "entrada: %.2fs  ->  salida: %.2fs", Double(inFile.length)/sr, Double(n)/sr))
print(String(format: "pico antes: %.3f  ->  pico después: %.3f  (reducción %.0f%%, gain=%.2f, +fade %dms)",
             peakBefore, peakAfter, (1 - peakAfter/peakBefore) * 100, gain, Int(Double(fade)/sr*1000)))
