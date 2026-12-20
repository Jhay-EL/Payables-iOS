//
//  PayableIconView.swift
//  Payables
//
//  Renders a Payable's custom Brandfetch / imported logo if configured,
//  falling back gracefully to its SF Symbol.
//

import SwiftUI

struct PayableIconView: View {
    let iconName: String
    let customIconFileName: String?
    var customIconData: Data? = nil
    var size: CGFloat = 44
    var symbolFontSize: CGFloat? = nil
    var foregroundColor: Color = .white
    var cornerRadius: CGFloat = 10
    var clipCustomIcon: Bool = true

    private var resolvedImage: PlatformImage? {
        if let cached = CustomIconsStore.shared.loadImage(fileName: customIconFileName) {
            return cached
        }
        if let customIconData, let image = PlatformImage(data: customIconData) {
            return image
        }
        return nil
    }

    var body: some View {
        if let image = resolvedImage {
            let img = platformImage(image)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)

            if clipCustomIcon {
                img.clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else {
                img
            }
        } else {
            Image(systemName: iconName)
                .font(.system(size: symbolFontSize ?? (size * 0.56), weight: .semibold))
                .foregroundStyle(foregroundColor)
                .frame(width: size, height: size)
        }
    }

    private func platformImage(_ image: PlatformImage) -> Image {
        #if canImport(UIKit)
        Image(uiImage: image)
        #elseif canImport(AppKit)
        Image(nsImage: image)
        #endif
    }
}
