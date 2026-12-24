import SwiftUI

// «دیدگاه‌ها و پاداش» (api_contract §25) - زبانه‌های «منتظر دیدگاه» و «صندوق پاداش»، هم‌متن پنل کاربر سایت
// معادل ui/rewards/ReviewRewardTabs.kt اپ اندروید

/// کارت آمار هم‌اندازه (ردیف‌های دوتایی)
private struct RewardStatCard: View {
    let label: String
    let value: Int64
    var gold: Bool = false
    @Environment(\.shkColors) private var colors
    @Environment(\.shkIsDark) private var isDark

    var body: some View {
        SiteCard(contentPadding: .hv(12, 12)) {
            Text(label).shkFont(11).foregroundColor(colors.onSurfaceVariant).lineLimit(1).truncationMode(.tail)
            Spacer().frame(height: 4)
            HStack(spacing: 0) {
                if gold {
                    RemixIcon(RemixIcons.CopperCoinFill, tint: RewardCoin, size: 16)
                    Spacer().frame(width: 4)
                }
                Text(formatTomanFa(value))
                    .shkFont(16, .bold)
                    .foregroundColor(gold ? rewardGoldText(isDark) : colors.onSurface)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - منتظر دیدگاه

struct AwaitingReviewsTab: View {
    let overview: ReviewRewardsResponse?
    let onRefresh: () async -> Void
    let onOpenReview: (_ order: String, _ productId: Int) -> Void

    var body: some View {
        let summary = overview?.summary ?? RewardBoxSummaryDto()
        let awaiting = overview?.awaiting ?? []
        ScrollView {
            LazyVStack(spacing: 10) {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        RewardStatCard(label: "موجودی صندوق پاداش", value: summary.balance, gold: true)
                        RewardStatCard(label: "کالای منتظر دیدگاه", value: Int64(awaiting.count))
                    }
                    HStack(spacing: 10) {
                        RewardStatCard(label: "پاداش قابل دریافت", value: awaiting.reduce(0) { $0 + $1.reward }, gold: true)
                        RewardStatCard(label: "کل پاداش‌ها", value: summary.earned)
                    }
                }
                if awaiting.isEmpty {
                    SiteEmptyState(icon: RemixIcons.ChatSmile2Line, title: "کالایی منتظر دیدگاه شما نیست.", subtitle: nil)
                        .padding(.top, 24)
                } else {
                    ForEach(Array(awaiting.enumerated()), id: \.offset) { _, row in
                        AwaitingRow(row: row, onWrite: { write(row) })
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 24)
        }
        .sitePullRefresh { await onRefresh() }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// فرم بومی دیدگاه همین کالا (§29)
    private func write(_ row: AwaitingReviewDto) {
        if let order = row.order, !order.isBlankShk, let id = row.product?.id, id > 0 { onOpenReview(order, id) }
    }
}

private struct AwaitingRow: View {
    let row: AwaitingReviewDto
    let onWrite: () -> Void
    @Environment(\.shkColors) private var colors

    var body: some View {
        SiteCard {
            HStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(colors.surfaceVariant)
                    RemoteImage(row.product?.image, contentScale: .crop)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .frame(width: 56, height: 56)
                Spacer().frame(width: 10)
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.product?.title ?? "محصول")
                        .shkFont(13, .bold, lineHeight: 21)
                        .foregroundColor(colors.onSurface)
                        .lineLimit(2)
                        .truncationMode(.tail)
                    Text(meta)
                        .shkFont(11, lineHeight: 18)
                        .foregroundColor(colors.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer().frame(height: 10)
            HStack(spacing: 0) {
                if row.reward > 0 {
                    RewardChip(text: "تا \(formatTomanFa(row.reward)) تومان")
                } else {
                    RewardChip(text: "بدون پاداش", muted: true)
                }
                Spacer(minLength: 0)
                SitePrimaryButton(text: "ثبت دیدگاه", onClick: onWrite, icon: RemixIcons.ChatNewLine, height: 38, fillWidth: true)
                    .frame(width: 130)
            }
        }
    }

    private var meta: String {
        var s = "سفارش \((row.order ?? "").toPersianDigits())"
        if let d = row.deadline, !d.isBlankShk { s += " · مهلت پاداش تا \(d.toPersianDigits())" }
        if row.early, let r = row.releaseAt, !r.isBlankShk { s += " · واریز پاداش بعد از پایان مهلت مرجوعی (\(r.toPersianDigits()))" }
        return s
    }
}

// MARK: - صندوق پاداش

struct RewardBoxTab: View {
    let repository: ReviewRewardRepository
    let onOpenProduct: (String) -> Void
    @Environment(\.shkColors) private var colors
    @Environment(\.shkIsDark) private var isDark

    @State private var summary: RewardBoxSummaryDto? = nil
    @State private var credits: [RewardCreditDto] = []
    @State private var early: [EarlyRewardDto] = []
    @State private var page = 1
    @State private var lastPage = 1
    @State private var loading = true
    @State private var loadingMore = false
    @State private var error: String? = nil

    private func load(_ p: Int) async {
        switch await repository.getBox(page: p) {
        case .success(let data):
            summary = data.summary ?? summary
            credits = p == 1 ? data.credits : credits + data.credits
            if p == 1 { early = data.early }
            page = data.pagination?.currentPage ?? p
            lastPage = data.pagination?.lastPage ?? p
            error = nil
        case .error(let message):
            if p == 1 { error = message }
        }
    }

    var body: some View {
        Group {
            if loading {
                SiteLoading(message: "در حال دریافت صندوق پاداش", icon: RemixIcons.CopperCoinLine)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error, credits.isEmpty {
                ScrollView {
                    SiteEmptyState(icon: RemixIcons.WifiOffLine, title: "دریافت صندوق پاداش ممکن نشد", subtitle: error)
                        .padding(16)
                }
                .sitePullRefresh { await load(1) }
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            await load(1)
            loading = false
        }
    }

    private var list: some View {
        let s = summary ?? RewardBoxSummaryDto()
        return ScrollView {
            LazyVStack(spacing: 10) {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        RewardStatCard(label: "موجودی صندوق", value: s.balance, gold: true)
                        RewardStatCard(label: "کل پاداش‌ها", value: s.earned)
                    }
                    HStack(spacing: 10) {
                        RewardStatCard(label: "استفاده‌شده در خرید", value: s.used)
                        RewardStatCard(label: "منقضی‌شده", value: s.expired)
                    }
                    // راهنمای صندوق (عین متن سایت)
                    HStack(alignment: .top, spacing: 0) {
                        RemixIcon(RemixIcons.InformationLine, tint: rewardGoldText(isDark), size: 16)
                        Spacer().frame(width: 6)
                        Text(note(s)).shkFont(12, lineHeight: 20).foregroundColor(colors.onSurface)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(rewardGoldSoft(isDark)))
                    ForEach(Array(early.enumerated()), id: \.offset) { _, e in EarlyRewardNotice(reward: e) }
                }
                if credits.isEmpty {
                    SiteEmptyState(icon: RemixIcons.CopperCoinLine, title: "هنوز پاداشی به صندوق شما واریز نشده است.", subtitle: nil)
                        .padding(.top, 24)
                } else {
                    ForEach(Array(credits.enumerated()), id: \.offset) { index, credit in
                        CreditCard(credit: credit, onOpenProduct: onOpenProduct)
                            .onAppear {
                                // صفحه‌ی بعد با رسیدن به انتهای لیست
                                if index == credits.count - 1 && page < lastPage && !loadingMore {
                                    loadingMore = true
                                    Task {
                                        await load(page + 1)
                                        loadingMore = false
                                    }
                                }
                            }
                    }
                    if loadingMore {
                        SiteLoading(icon: RemixIcons.CopperCoinLine).frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 24)
        }
        .sitePullRefresh { await load(1) }
    }

    private func note(_ s: RewardBoxSummaryDto) -> String {
        var t = "صندوق پاداش جدا از کیف پول است و فقط در صفحه‌ی پرداخت خرج می‌شود"
        if s.minCart > 0 { t += " (خرید بالای \(formatTomanFa(s.minCart)) تومان)" }
        t += "."
        if let n = s.nextExpire { t += " \(formatTomanFa(n.amount)) تومان تا \((n.at ?? "").toPersianDigits()) منقضی می‌شود." }
        return t
    }
}

private func rewardSourceLabel(_ source: String?) -> String {
    switch source {
    case "review": return "پاداش دیدگاه"
    case "refund": return "برگشت از سفارش"
    case "admin": return "اصلاح مدیر"
    case "admin_decrease": return "کسر مدیر"
    default: return "پاداش"
    }
}

private struct CreditCard: View {
    let credit: RewardCreditDto
    let onOpenProduct: (String) -> Void
    @Environment(\.shkColors) private var colors
    @Environment(\.shkIsDark) private var isDark

    var body: some View {
        let decrease = credit.source == "admin_decrease"
        let slug = credit.product?.slug
        SiteCard(onClick: (slug?.isBlankShk == false) ? { onOpenProduct(slug!) } : nil) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(rewardSourceLabel(credit.source)).shkFont(13, .bold).foregroundColor(colors.onSurface)
                    if let sub = credit.product?.title ?? credit.description, !sub.isBlankShk {
                        Text(sub).shkFont(11, lineHeight: 18).foregroundColor(colors.onSurfaceVariant).lineLimit(2).truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Spacer().frame(width: 8)
                Text((decrease ? "-" : "+") + formatTomanFa(credit.amount))
                    .shkFont(15, .bold)
                    .foregroundColor(decrease ? colors.error : rewardGoldText(isDark))
            }
            Spacer().frame(height: 8)
            SiteDashedDivider()
            SiteKeyValueRow(label: "تاریخ", value: (credit.at ?? "-").toPersianDigits(), icon: RemixIcons.CalendarLine)
            if let order = credit.order, !order.isBlankShk {
                SiteKeyValueRow(label: "سفارش", value: order.toPersianDigits(), icon: RemixIcons.FileList3Line)
            }
            if !decrease {
                SiteKeyValueRow(label: "مانده", value: "\(formatTomanFa(credit.remaining)) تومان", icon: RemixIcons.CopperCoinLine)
                SiteKeyValueRow(label: "انقضا", value: (credit.expiresAt ?? "-").toPersianDigits(), icon: RemixIcons.TimeLine)
            }
            ForEach(Array(credit.spent.enumerated()), id: \.offset) { _, u in
                SiteKeyValueRow(
                    label: "استفاده در سفارش",
                    value: "\(formatTomanFa(u.amount)) — \(u.status == "admin" ? "کسر مدیر" : (u.order ?? "-").toPersianDigits())",
                    icon: RemixIcons.ShoppingBag3Line
                )
            }
            // وضعیت (ردیف «کسر مدیر» وضعیت ندارد)
            if !decrease {
                let status: (String, Color) = {
                    switch credit.status {
                    case "used": return ("استفاده شد", SiteStatusColors.Neutral)
                    case "expired": return ("منقضی شد", colors.error)
                    default: return ("قابل استفاده", SiteStatusColors.Success)
                    }
                }()
                Spacer().frame(height: 6)
                SiteStatusChip(text: status.0, color: status.1)
            }
        }
    }
}

/** پاداش دیدگاه زودهنگام که بعد از پایان مهلت مرجوعی سفارش واریز می‌شود (سایت: .rr-early) */
private struct EarlyRewardNotice: View {
    let reward: EarlyRewardDto
    @Environment(\.shkColors) private var colors

    private var text: String {
        let product = reward.product.flatMap { $0.isBlankShk ? nil : " «\($0)»" } ?? ""
        let date = reward.releaseAt.flatMap { $0.isBlankShk ? nil : " (\($0.toPersianDigits()))" } ?? ""
        return "\(formatTomanFa(reward.amount)) تومان پاداش دیدگاه\(product)، بعد از پایان مهلت مرجوعی سفارش\(date) و تأیید دیدگاه واریز می‌شود."
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            RemixIcon(RemixIcons.TimeLine, tint: RewardCoin, size: 18)
            Spacer().frame(width: 8)
            Text(text)
                .shkFont(13, lineHeight: 24)
                .foregroundColor(colors.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(RewardCoin.opacity(0.12)))
    }
}
