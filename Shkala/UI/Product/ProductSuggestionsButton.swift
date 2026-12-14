import SwiftUI

/**
 * معادل ui/product/ProductSuggestionsButton.kt اپ اندروید
 * دکمه‌ی «محصولات پیشنهادی» صفحه‌ی محصول (هم‌طرح ProductSuggestionsButton.vue سایت).
 * طرح ۱: کارت روشن با حداکثر ۳ تصویر روی هم + «+N». طرح ۴: نوار رنگ اصلی؛ ۱ تا ۲ پیشنهاد = محصول فعلی + پیشنهادها
 * با «+»، بیشتر = فقط ۳ تصویر روی هم بدون حاشیه و بدون «+N». تیتر همیشه یک‌خطی (حداکثر ۳۰ نویسه از سرور، وگرنه «…»).
 * اول دکمه یک نقطه‌ی رنگ اصلی (روی طرح ۴ سفید) نرم روشن و خاموش می‌شود.
 */
struct ProductSuggestionsButton: View {
    let data: SuggestionButtonDto
    let mainImage: String?
    let onClick: () -> Void

    @Environment(\.shkColors) private var colors
    @Environment(\.shkIsDark) private var isDark

    var body: some View {
        let style4 = data.style == 4
        let equation = style4 && data.count <= 2
        let shown = Array(data.images.prefix(equation ? 2 : 3))
        let more = (!style4 && data.count > 3) ? data.count - 3 : 0
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let fg: Color = style4 ? .white : colors.onSurface

        Button(action: onClick) {
            HStack(spacing: style4 ? 8 : 7) {
                SuggestionBlinkingDot(color: style4 ? .white : colors.primary)

                if equation {
                    HStack(spacing: 0) {
                        eqThumb(mainImage)
                        ForEach(Array(shown.enumerated()), id: \.offset) { _, img in
                            Text("+").shkFont(10).foregroundColor(fg.opacity(0.7)).padding(.horizontal, 2)
                            eqThumb(img.image)
                        }
                    }
                } else {
                    // تصاویر روی هم (مثل سایت): اولی سمت چپ و زیر، بعدی‌ها و «+N» (کنار نقطه) رویش
                    let ring: Color = isDark ? colors.surface : .white
                    let thumbBg: Color = isDark ? Color(argb: 0xFF353542) : Color(argb: 0xFFF3F5F7)
                    HStack(spacing: style4 ? -7 : -12) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { i, img in
                            ZStack {
                                Circle().fill(style4 ? Color.white : ring)
                                Circle().fill(style4 ? Color.white : thumbBg).padding(style4 ? 0 : 2.5)
                                if img.image != nil {
                                    RemoteImage(img.image, contentScale: .fit)
                                        .background(Color.white)
                                        .clipShape(Circle())
                                        .padding(style4 ? 0 : 2.5)
                                }
                            }
                            .frame(width: 32, height: 32)
                            .zIndex(Double(i + 1))
                        }
                        if more > 0 {
                            ZStack {
                                Circle().fill(ring)
                                Circle().fill(colors.primary).padding(2.5)
                                Text("+\(more.toPersianDigits())").shkFont(11, .bold).foregroundColor(.white)
                            }
                            .frame(width: 32, height: 32)
                            .zIndex(5)
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                }

                VStack(alignment: .leading, spacing: 0) {
                    Text(data.title)
                        .shkFont(12.5, .bold)
                        .foregroundColor(fg)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text("\(data.count.toPersianDigits()) محصول پیشنهادی")
                        .shkFont(11)
                        .foregroundColor(style4 ? Color.white.opacity(0.8) : colors.onSurfaceVariant)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                RemixIcon(RemixIcons.ArrowLeftSLine, tint: style4 ? .white : colors.primary, size: 18)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity)
            .background(
                ZStack {
                    if style4 {
                        colors.primary
                        // سایه‌ی تیره روی رنگ اصلی + دایره‌ی کم‌رنگ تزئینی (مثل سایت)
                        LinearGradient(colors: [Color.black.opacity(0.45), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.75, y: 0.75))
                            .environment(\.layoutDirection, .leftToRight)
                        GeometryReader { _ in
                            Circle().fill(Color.white.opacity(0.07)).frame(width: 140, height: 140).offset(x: -40, y: -60)
                        }
                        .environment(\.layoutDirection, .leftToRight)
                    } else {
                        colors.surface
                    }
                }
            )
            .clipShape(shape)
            .overlay {
                if !style4 {
                    shape.strokeBorder(isDark ? Color(argb: 0xFF353542) : colors.primary.opacity(0.2), lineWidth: 1.5)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(SitePressStyle())
        .accessibilityLabel("مشاهده محصولات پیشنهادی")
    }

    /// تصویر معادله‌ی طرح ۴ (محصول فعلی + پیشنهادها)
    private func eqThumb(_ image: String?) -> some View {
        ZStack {
            Color.white
            if image != nil { RemoteImage(image, contentScale: .fit) }
        }
        .frame(width: 26, height: 26)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// نقطه‌ی اعلان: روشن و خاموش شدن نرم + موج محو (۲.۴ ثانیه؛ مثل psbBlink / psbPing سایت)
private struct SuggestionBlinkingDot: View {
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4)
            // روشن/خاموش: ۱ → ۰٫۳۵ → ۱
            let half = t < 1.2 ? t / 1.2 : (2.4 - t) / 1.2
            let blink = 1 - 0.65 * half
            // موج: در ۷۰٪ اول بزرگ و محو می‌شود
            let ping = min(t / 1.68, 1)
            ZStack {
                Circle().fill(color)
                    .frame(width: size, height: size)
                    .scaleEffect(1 + 1.8 * ping)
                    .opacity(0.5 * (1 - ping))
                Circle().fill(color)
                    .frame(width: size, height: size)
                    .opacity(blink)
            }
            .frame(width: size, height: size)
        }
    }
}
