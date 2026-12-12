import AirCursorCore
import SwiftUI

/// Draws mirrored Vision hand skeleton segments, joint markers, and optional calibration bounds.
struct HandLandmarkOverlayView: View {
    let observation: HandObservation?
    var secondaryObservation: HandObservation? = nil
    let trackingStatus: TrackingStatus
    var calibrationRegion: CalibrationRegion? = nil

    private let processor = LandmarkProcessor()

    var body: some View {
        Canvas { context, size in
            if let region = calibrationRegion {
                let rect = CGRect(
                    x: region.minX * size.width,
                    y: region.minY * size.height,
                    width: max((region.maxX - region.minX) * size.width, 1),
                    height: max((region.maxY - region.minY) * size.height, 1)
                )
                context.stroke(
                    Path(rect),
                    with: .color(.mint.opacity(0.75)),
                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                )
            }

            let lineOpacity: Double = trackingStatus == .temporaryLoss ? 0.45 : 0.9

            if let observation {
                drawHand(observation, in: &context, size: size, lineColor: .cyan.opacity(lineOpacity), opacity: lineOpacity)
            }
            if let secondaryObservation {
                drawHand(secondaryObservation, in: &context, size: size, lineColor: .orange.opacity(0.8), opacity: 0.8)
            }
        }
        .allowsHitTesting(false)
    }

    private func drawHand(
        _ observation: HandObservation,
        in context: inout GraphicsContext,
        size: CGSize,
        lineColor: Color,
        opacity: Double
    ) {
        for (start, end) in observation.skeletonSegments {
            let p1 = canvasPoint(for: start.location, in: size)
            let p2 = canvasPoint(for: end.location, in: size)
            var path = Path()
            path.move(to: p1)
            path.addLine(to: p2)
            context.stroke(path, with: .color(lineColor), lineWidth: 2)
        }

        for landmark in observation.visibleLandmarks {
            let pt = canvasPoint(for: landmark.location, in: size)
            let radius: CGFloat = isPrimaryTip(landmark, in: observation) ? 6 : 4
            let rect = CGRect(
                x: pt.x - radius,
                y: pt.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            let color: Color = landmark.confidence >= 0.7 ? .green : .yellow
            context.fill(Path(ellipseIn: rect), with: .color(color.opacity(opacity)))
        }
    }

    private func canvasPoint(for raw: NormalizedPoint, in size: CGSize) -> CGPoint {
        let normalized = processor.normalizeToTopLeft(raw, mirrored: true)
        return CGPoint(x: normalized.x * size.width, y: normalized.y * size.height)
    }

    private func isPrimaryTip(_ landmark: TrackedLandmark, in observation: HandObservation) -> Bool {
        landmark == observation.indexTip || landmark == observation.thumbTip
    }
}
