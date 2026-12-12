// Draws the app icon: two overlapping glass discs (two accounts). Usage: swift make-icon.swift out.png
import AppKit
import SwiftUI

struct Icon: View {
    func disc(_ a: Color, _ b: Color) -> some View {
        Circle().fill(LinearGradient(colors: [a, b], startPoint: .top, endPoint: .bottom))
            .overlay(Circle().strokeBorder(.white.opacity(0.55), lineWidth: 10))
            .frame(width: 400, height: 400)
    }
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.10, green: 0.16, blue: 0.26), Color(red: 0.03, green: 0.06, blue: 0.12)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
            disc(.teal, Color(red: 0.05, green: 0.35, blue: 0.5)).offset(x: 95, y: -80).opacity(0.9)
            disc(Color(red: 1, green: 0.78, blue: 0.36), .orange).offset(x: -95, y: 80).opacity(0.86)
        }.frame(width: 1024, height: 1024)
    }
}
MainActor.assumeIsolated {
    let image = ImageRenderer(content: Icon()).cgImage!
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
