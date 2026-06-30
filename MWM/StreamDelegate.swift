import ScreenCaptureKit
import VideoToolbox

class StreamDelegate: NSObject, SCStreamOutput {
    weak var appDelegate: AppDelegate?

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        
        var cgImage: CGImage?
        VTCreateCGImageFromCVPixelBuffer(imageBuffer, options: nil, imageOut: &cgImage)
        
        if let image = cgImage {
            appDelegate?.updateImage(image)
        }
    }
}
