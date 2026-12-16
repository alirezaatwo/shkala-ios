import SwiftUI

// پاداش دیدگاه / «صندوق پاداش» (api_contract §25) - رنگ‌ها هم‌رنگ سایت (پنل کاربر و صفحه‌ی پرداخت)
// معادل ui/rewards/RewardKit.kt اپ اندروید

/// رنگ سکه‌ی صندوق پاداش (سایت: .reward-box-coin #f8a203)
let RewardCoin = Color(argb: 0xFFF8A203)

/// متن طلایی چیپ‌ها و مبالغ پاداش (سایت: .rr-chip #e08f00)
let RewardGold = Color(argb: 0xFFE08F00)

/// پس‌زمینه‌ی چیپ طلایی (سایت: روشن #fff4dd، تیره #4a3d22)
func rewardGoldSoft(_ isDark: Bool) -> Color { isDark ? Color(argb: 0xFF4A3D22) : Color(argb: 0xFFFFF4DD) }

/// متن چیپ طلایی (سایت: روشن #e08f00، تیره #f4e6c8)
func rewardGoldText(_ isDark: Bool) -> Color { isDark ? Color(argb: 0xFFF4E6C8) : RewardGold }

/// چیپ طلایی «تا ۲۳٬۰۰۰ تومان» / «+۵٬۰۰۰»
struct RewardChip: View {
    let text: String
    var muted: Bool = false
    var icon: String? = RemixIcons.CopperCoinFill
    @Environment(\.shkIsDark) private var isDark

    var body: some View {
        let mutedColor = Color(argb: 0xFF8A94A6)
        let bg = muted ? mutedColor.opacity(0.12) : rewardGoldSoft(isDark)
        let fg = muted ? mutedColor : rewardGoldText(isDark)
        HStack(spacing: 0) {
            if let icon, !muted {
                RemixIcon(icon, tint: RewardCoin, size: 13)
                Spacer().frame(width: 4)
            }
            Text(text).shkFont(11, .bold).foregroundColor(fg).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(bg))
    }
}
