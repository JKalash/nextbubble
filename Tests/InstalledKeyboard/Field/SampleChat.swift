import UIKit

/// The same fictional chat reaches the Share view as PNG bytes in the lab
/// and as a UIKit image through the system share sheet.
enum SampleChat {
    static func image() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 1170, height: 2532)
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            func draw(_ line: String, _ x: CGFloat, _ y: CGFloat, bubble: Bool = false) {
                let text = NSAttributedString(string: line,
                    attributes: [.font: UIFont.systemFont(ofSize: 50), .foregroundColor: UIColor.black])
                let width = text.size().width
                let left = x < 0.5 ? x * size.width : x * size.width - (x == 0.5 ? width / 2 : width)
                let rect = CGRect(origin: CGPoint(x: left, y: y * size.height), size: text.size())
                if bubble {
                    UIColor(white: 0.9, alpha: 1).setFill()
                    UIBezierPath(roundedRect: rect.insetBy(dx: -26, dy: -18), cornerRadius: 28).fill()
                }
                text.draw(in: rect)
            }
            draw("Mira", 0.5, 0.07)
            draw("Private appointment", 0.09, 0.25, bubble: true)
            draw("I finish at five", 0.91, 0.36, bubble: true)
            draw("Coffee at six?", 0.09, 0.48, bubble: true)
            draw("Type a message", 0.09, 0.90)
        }
    }
}
