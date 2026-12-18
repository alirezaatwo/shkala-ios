import SwiftUI

/// رنگ دستیار هوشمند «تانا» (همان #757ad1 سایت)
let TanaColor = Color(red: 0x75 / 255.0, green: 0x7A / 255.0, blue: 0xD1 / 255.0)

/**
 * §26 «خلاصه‌ی نظر خریداران» به قلم تانا — بالای فهرست دیدگاه‌ها (مثل سایت).
 */
struct TanaSummaryCard: View {
    let summary: CommentSummaryDto
    @Environment(\.shkColors) private var colors

    var body: some View {
        let text = (summary.summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            SiteCard(color: TanaColor.opacity(0.06), borderColor: TanaColor.opacity(0.35)) {
                HStack(spacing: 0) {
                    RemixIcon(RemixIcons.Sparkling2Line, tint: TanaColor, size: 18)
                    Spacer().frame(width: 6)
                    Text("خلاصه‌ی نظر خریداران").shkFont(13, .bold).foregroundColor(colors.onSurface)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("به قلم \(summary.by ?? "تانا") از \(summary.count.toPersianDigits()) دیدگاه")
                        .shkFont(10).foregroundColor(colors.onSurfaceVariant)
                }
                Text(text).shkFont(12, lineHeight: 22).foregroundColor(colors.onSurface).padding(.top, 6)
                let pros = summary.pros.filter { !$0.isBlankShk }
                let cons = summary.cons.filter { !$0.isBlankShk }
                if !pros.isEmpty || !cons.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(pros.enumerated()), id: \.offset) { _, p in
                            TanaPointRow(icon: RemixIcons.AddCircleLine, text: p, color: SiteStatusColors.Success)
                        }
                        ForEach(Array(cons.enumerated()), id: \.offset) { _, c in
                            TanaPointRow(icon: RemixIcons.IndeterminateCircleLine, text: c, color: colors.error)
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
    }
}

private struct TanaPointRow: View {
    let icon: String
    let text: String
    let color: Color
    @Environment(\.shkColors) private var colors

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            RemixIcon(icon, tint: color, size: 15).padding(.top, 3)
            Spacer().frame(width: 6)
            Text(text).shkFont(12, lineHeight: 21).foregroundColor(colors.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/**
 * §26 «پرسش‌های متداول» تأییدشده‌ی محصول — بالای فهرست پرسش‌ها، هر مورد با لمس باز/بسته می‌شود (مثل details سایت).
 */
struct TanaFaqCard: View {
    let faq: [ProductFaqDto]
    @Environment(\.shkColors) private var colors

    var body: some View {
        let items = faq.filter { !($0.q ?? "").isBlankShk && !($0.a ?? "").isBlankShk }
        if !items.isEmpty {
            SiteCard {
                HStack(spacing: 0) {
                    RemixIcon(RemixIcons.QuestionnaireLine, tint: TanaColor, size: 18)
                    Spacer().frame(width: 6)
                    Text("پرسش‌های متداول").shkFont(13, .bold).foregroundColor(colors.onSurface)
                }
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    TanaFaqRow(item: item)
                }
            }
        }
    }
}

private struct TanaFaqRow: View {
    let item: ProductFaqDto
    @State private var open = false
    @Environment(\.shkColors) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SiteDashedDivider().padding(.vertical, 8)
            HStack(spacing: 0) {
                RemixIcon(open ? RemixIcons.ArrowDownSLine : RemixIcons.ArrowLeftSLine, tint: colors.onSurfaceVariant, size: 16)
                Spacer().frame(width: 4)
                Text(item.q ?? "").shkFont(12, .bold, lineHeight: 21).foregroundColor(colors.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { open.toggle() } }
            if open {
                Text(item.a ?? "").shkFont(12, lineHeight: 21).foregroundColor(colors.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4).padding(.leading, 20)
                    .transition(.opacity)
            }
        }
    }
}

/// نشان «پاسخ :name» برای پاسخ‌های تانا (پرسش و دیدگاه)
struct TanaAnswerLabel: View {
    let name: String?

    var body: some View {
        let n = (name?.isBlankShk == false) ? name! : "تانا"
        HStack(spacing: 0) {
            RemixIcon(RemixIcons.Sparkling2Line, tint: TanaColor, size: 13)
            Spacer().frame(width: 3)
            Text("پاسخ \(n)").shkFont(11, .bold).foregroundColor(TanaColor)
        }
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(TanaColor.opacity(0.12)))
    }
}
