import SwiftUI
import PhotosUI

// ===================================================================================
// معادل ui/rewards/OrderReviewScreen.kt
// فرم بومی «دیدگاه سفارش» (api_contract §29) - معادل صفحه‌ی /rv/ سایت (Main/Review/Order.vue)
// همه‌ی کالاهای سفارش با هم، یا فقط یک کالا (initialProductId). متن‌ها عین سایت.
// هر کالا با درخواست جدا ثبت می‌شود تا خطای یکی (مثلاً قطع اینترنت) بقیه را از بین نبرد.
// ===================================================================================

extension Notification.Name {
    /// بعد از ثبت دیدگاه: صفحه‌های زیرین (جزئیات سفارش، منتظر دیدگاه) داده را دوباره می‌گیرند
    static let shkOrderReviewSent = Notification.Name("shkOrderReviewSent")
}

private let MAX_TAGS = 5
private let MAX_TAG_LENGTH = 60
private let MAX_CONTENT = 5000
private let RatingTexts = ["", "خیلی بد", "بد", "معمولی", "خوب", "عالی"]

/// پیش‌نویس فرم یک کالا
struct ReviewDraft {
    var rating = 0
    var content = ""
    var pros: [String] = []
    var cons: [String] = []
    var proInput = ""
    var conInput = ""
    var suggest: Bool? = nil
    var images: [Data] = []
    var include = true

    var isDirty: Bool {
        rating > 0 || !content.isBlankShk || !pros.isEmpty || !cons.isEmpty ||
            !proInput.isBlankShk || !conInput.isBlankShk || suggest != nil || !images.isEmpty
    }
}

/// متن تایپ‌شده در کادر نقطه‌ی قوت/ضعف که کاربر «افزودن» را نزده هم حساب می‌شود
private func tagsForSubmit(_ tags: [String], _ pending: String) -> [String] {
    let extra = String(pending.trimmingCharacters(in: .whitespacesAndNewlines).prefix(MAX_TAG_LENGTH))
    return extra.isEmpty || tags.count >= MAX_TAGS || tags.contains(extra) ? tags : tags + [extra]
}

/// قوانین پاداش صفحه به شکل فرم دیدگاه محصول تا محاسبه (calcReviewReward) مشترک بماند
private func calcOf(_ page: OrderReviewPageDto, _ row: OrderReviewRowDto, _ d: ReviewDraft?) -> ReviewRewardCalc? {
    guard let v = row.values else { return nil }
    var rules = ProductReviewRewardDto()
    rules.eligible = page.active
    rules.isBuyer = true
    rules.minLength = page.minLength
    rules.longLength = page.longLength
    rules.imageMax = page.imageMax
    return calcReviewReward(
        v: v, rules: rules, content: d?.content ?? "", rating: d?.rating ?? 0, images: d?.images.count ?? 0,
        pros: d?.pros.isEmpty == false, cons: d?.cons.isEmpty == false, suggest: d?.suggest != nil, imagesAllowed: true
    )
}

/// آماده‌ی ارسال: ستاره + حداقل متن (کالای بدون پاداشِ مهلت‌گذشته: هر متنی، مثل فرم صفحه‌ی کالا)
private func isReady(_ page: OrderReviewPageDto, _ row: OrderReviewRowDto, _ d: ReviewDraft) -> Bool {
    d.rating > 0 && reviewTextLength(d.content) >= (row.state == "expired" ? 1 : max(page.minLength, 1))
}

/// متنی شروع شده ولی به حداقل حروف پاداش نرسیده
private func isShort(_ page: OrderReviewPageDto, _ row: OrderReviewRowDto, _ d: ReviewDraft) -> Bool {
    row.state != "expired" && d.include && (d.rating > 0 || !d.content.isBlankShk) && reviewTextLength(d.content) < page.minLength
}

private func toman(_ n: Int64) -> String { "\(formatTomanFa(n)) تومان" }

private func hasPaidStatus(_ status: String?) -> Bool { status == "pending" || status == "granted" }

private func reviewParts(_ row: OrderReviewRowDto, _ d: ReviewDraft) -> [MultipartPart] {
    var parts: [MultipartPart] = [
        .text("rating", String(d.rating)),
        .text("content", d.content.trimmingCharacters(in: .whitespacesAndNewlines)),
    ]
    if row.state == "early" { parts.append(.text("received", "1")) }
    if let s = d.suggest { parts.append(.text("suggest", s ? "suggest" : "not_suggest")) }
    parts += tagsForSubmit(d.pros, d.proInput).map { .text("strengths[]", $0) }
    parts += tagsForSubmit(d.cons, d.conInput).map { .text("weakness[]", $0) }
    return parts + reviewImageParts(d.images)
}

// MARK: - وضعیت صفحه

@MainActor
final class OrderReviewModel: ObservableObject {
    enum Stage { case loading, error, notSent, ask, notYet, form, thanks }

    let load: () async -> ApiResult<OrderReviewPageDto>
    let submit: (Int, [MultipartPart]) async -> OrderReviewSubmitResponse
    let fx = RewardFxState()

    @Published var page: OrderReviewPageDto? = nil
    @Published var error: String? = nil
    // فقط یک کالا، یا nil = همه‌ی کالاهای سفارش («ثبت نظر کالای بعدی» این را عوض می‌کند)
    @Published var productId: Int?
    // «بله، تحویل گرفتم»: وضعیت سفارش تغییری نمی‌کند، فقط فرم کالاهای در مهلت مرجوعی باز می‌شود
    @Published var received = false
    @Published var notYet = false
    // nil = اولین کالای قابل نوشتن؛ ۰ = همه بسته
    @Published var openId: Int? = nil
    @Published var drafts: [Int: ReviewDraft] = [:]
    @Published var submitting = false
    @Published var checkingText = false
    var findDuplicates: ([(Int, String)]) async -> Set<Int> = { _ in [] }

    init(productId: Int?, load: @escaping () async -> ApiResult<OrderReviewPageDto>, submit: @escaping (Int, [MultipartPart]) async -> OrderReviewSubmitResponse, findDuplicates: @escaping ([(Int, String)]) async -> Set<Int> = { _ in [] }) {
        self.findDuplicates = findDuplicates
        self.productId = productId
        self.load = load
        self.submit = submit
    }

    var allRows: [OrderReviewRowDto] { page?.items ?? [] }
    var rows: [OrderReviewRowDto] { productId == nil ? allRows : allRows.filter { $0.productId == productId } }
    var hasEarly: Bool { rows.contains { $0.state == "early" } }

    // کالای مهلت‌گذشته فقط وقتی کار دیگری در صفحه نمانده فرمش باز است (دیدگاه بدون پاداش)
    var writable: [OrderReviewRowDto] {
        let canOpen = rows.filter { $0.state == "open" || ($0.state == "early" && received) }
        if !canOpen.isEmpty { return canOpen }
        return !hasEarly && !rows.contains { $0.state == "done" } ? rows.filter { $0.state == "expired" } : []
    }

    var stage: Stage {
        if page == nil { return error != nil ? .error : .loading }
        if rows.isEmpty { return .notSent }
        if !writable.isEmpty { return .form }
        if hasEarly { return notYet ? .notYet : .ask }
        return .thanks
    }

    /// کالای بازِ فهرست: اگر کالای باز ثبت شد، اولین کالای باقی‌مانده
    var currentOpenId: Int {
        let w = writable
        if openId == 0 { return 0 }
        return w.first { $0.productId == openId }?.productId ?? w.first?.productId ?? 0
    }

    var ready: [OrderReviewRowDto] {
        guard let page else { return [] }
        return writable.filter { r in drafts[r.productId].map { $0.include && isReady(page, r, $0) } ?? false }
    }

    var short: [OrderReviewRowDto] {
        guard let page else { return [] }
        return writable.filter { r in drafts[r.productId].map { isShort(page, r, $0) } ?? false }
    }

    var dirty: Bool { stage == .form && writable.contains { drafts[$0.productId]?.isDirty == true } }

    func reload() async {
        error = nil
        switch await load() {
        case .success(let data): page = data
        case .error(let message): error = message
        }
    }

    func confirmReceived() {
        received = true
        notYet = false
    }

    func binding(_ id: Int) -> Binding<ReviewDraft> {
        Binding(get: { self.drafts[id] ?? ReviewDraft() }, set: { self.drafts[id] = $0 })
    }

    func send() async {
        let list = ready
        guard !list.isEmpty, !submitting else { return }
        submitting = true
        var saved = 0
        var failure: String? = nil
        for row in list {
            guard let d = drafts[row.productId] else { continue }
            let result = await submit(row.productId, reviewParts(row, d))
            guard result.status == "ok" || result.code == "already_commented" else {
                failure = result.message
                // اینترنت قطع است: بقیه هم نمی‌روند؛ متن‌ها در صفحه می‌مانند
                if result.code == "network" { break }
                continue
            }
            saved += 1
            // همان لحظه «ثبت شده» می‌شود تا دوباره ارسال نشود؛ بعد اطلاعات کامل از سرور می‌آید
            if let i = page?.items.firstIndex(where: { $0.productId == row.productId }) {
                page?.items[i].state = "done"
                page?.items[i].values = nil
                page?.items[i].commentStatus = "awaiting"
                page?.items[i].reward = result.reward.map { OrderReviewRewardDto(amount: $0.amount, status: $0.status, early: row.state == "early") }
            }
            drafts[row.productId] = nil
        }
        if saved > 0 {
            if case .success(let data) = await load() { page = data }
            NotificationCenter.default.post(name: .shkOrderReviewSent, object: nil)
        }
        submitting = false
        if saved > 0 && page?.active == true { fx.rain() }
        if let failure {
            ShkToast.shared.show(failure, long: true)
        } else if saved > 0 {
            ShkToast.shared.show("\(saved.toPersianDigits()) دیدگاه ثبت شد.")
        }
    }
}

// MARK: - صفحه

struct OrderReviewScreen: View {
    let onBack: () -> Void
    let onOpenRewardBox: () -> Void
    @StateObject private var model: OrderReviewModel

    init(orderUuid: String, initialProductId: Int?, onBack: @escaping () -> Void, onOpenRewardBox: @escaping () -> Void) {
        self.onBack = onBack
        self.onOpenRewardBox = onOpenRewardBox
        let repository = ReviewRewardRepository()
        _model = StateObject(wrappedValue: OrderReviewModel(
            productId: initialProductId,
            load: { await repository.getOrderReview(orderUuid) },
            submit: { await repository.submitOrderReview(orderUuid, productId: $0, parts: $1) },
            findDuplicates: { await repository.findDuplicateTexts($0, orderForm: true) }
        ))
    }

    var body: some View {
        OrderReviewContent(model: model, fx: model.fx, onBack: onBack, onOpenRewardBox: onOpenRewardBox)
    }
}

struct OrderReviewContent: View {
    @ObservedObject var model: OrderReviewModel
    let fx: RewardFxState
    let onBack: () -> Void
    let onOpenRewardBox: () -> Void
    var fxFixedTime: Double? = nil
    @Environment(\.shkColors) private var colors

    var body: some View {
        let stage = model.stage
        ZStack {
            VStack(spacing: 0) {
                SitePageTopBar(
                    title: model.productId == nil ? "دیدگاه سفارش" : "ثبت دیدگاه",
                    onBack: leave,
                    subtitle: model.page?.order?.uuid.map { "سفارش \($0.toPersianDigits())" }
                )
                if stage == .loading {
                    SiteLoading(message: "در حال دریافت کالاهای سفارش", icon: RemixIcons.ChatQuoteLine)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if stage == .error {
                    SiteEmptyState(
                        icon: RemixIcons.WifiOffLine, title: "دریافت اطلاعات ممکن نشد", subtitle: model.error,
                        actionLabel: "تلاش دوباره", onAction: { Task { await model.reload() } }
                    )
                    .padding(16)
                    Spacer(minLength: 0)
                } else if let page = model.page {
                    ScrollView {
                        VStack(spacing: 12) {
                            switch stage {
                            case .form: ReviewFormView(model: model, fx: fx, page: page)
                            case .ask: AskView(page: page, rows: model.rows, onYes: model.confirmReceived, onNo: { model.notYet = true })
                            case .thanks:
                                ThanksView(
                                    page: page, rows: model.rows,
                                    next: model.productId == nil ? nil : model.allRows.first { $0.productId != model.productId && ($0.state == "open" || $0.state == "early") },
                                    onNext: { id in
                                        model.productId = id
                                        model.notYet = false
                                    },
                                    onOpenRewardBox: onOpenRewardBox,
                                    onBack: onBack
                                )
                            default: WaitView(notSent: stage == .notSent, rewarded: page.active, onReceived: model.confirmReceived, onBack: onBack)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 2)
                        .padding(.bottom, 24)
                    }
                    // با عوض شدن کالا یا نما، اسکرول از بالا شروع شود
                    .id("\(stage)-\(model.productId ?? 0)")
                    .scrollDismissesKeyboard(.interactively)
                    if stage == .form { sendBar(page) }
                }
            }
            RewardFxOverlay(fx: fx, fixedTime: fxFixedTime)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(colors.background.ignoresSafeArea())
        .task { if model.page == nil { await model.reload() } }
    }

    private func leave() {
        if model.submitting { return }
        guard model.dirty else { return onBack() }
        hideKeyboard()
        ShkDialogCenter.shared.show {
            SiteDialogContent(
                title: "دیدگاه شما هنوز ارسال نشده",
                icon: RemixIcons.ChatDeleteLine,
                message: "اگر برگردید، متن و تصاویری که وارد کرده‌اید پاک می‌شود.",
                confirmText: "ادامه‌ی نوشتن",
                onConfirm: { ShkDialogCenter.shared.dismiss() },
                dismissText: "خروج",
                onDismiss: {
                    ShkDialogCenter.shared.dismiss()
                    onBack()
                }
            )
        }
    }

    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    /// نوار پایین: مجموع پاداش آماده + دکمه‌ی ارسال
    private func sendBar(_ page: OrderReviewPageDto) -> some View {
        let ready = model.ready
        let sum = ready.reduce(Int64(0)) { $0 + (calcOf(page, $1, model.drafts[$1.productId])?.sum ?? 0) }
        let minLength = model.writable.allSatisfy { $0.state == "expired" } ? 0 : page.minLength
        return SendBar(readyCount: ready.count, readySum: sum, minLength: minLength, canSend: !ready.isEmpty || !model.short.isEmpty, loading: model.submitting || model.checkingText) {
            trySend()
        }
    }

    // کوتاه بودن متن همین‌جا بررسی می‌شود، تکراری بودن در سرور (مثل صفحه‌ی /rv/ سایت)
    private func trySend(skipShort: Bool = false) {
        guard !model.checkingText, !model.submitting else { return }
        hideKeyboard()
        let short = model.short
        if !skipShort && !short.isEmpty { return showWarning("too_short", short) }
        let ready = model.ready
        guard !ready.isEmpty else { return }
        model.checkingText = true
        Task {
            let duplicates = await model.findDuplicates(ready.map { ($0.productId, model.drafts[$0.productId]?.content ?? "") })
            model.checkingText = false
            let repeated = ready.filter { duplicates.contains($0.productId) }
            if repeated.isEmpty { await model.send() } else { showWarning("duplicate", repeated) }
        }
    }

    private func showWarning(_ kind: String, _ items: [OrderReviewRowDto]) {
        let readyCount = model.ready.count
        // کالای مشکل‌دار باز شود تا متنش اصلاح شود
        let back = { if let id = items.first?.productId { model.openId = id } }
        ShkDialogCenter.shared.show(onDismissRequest: back) {
            ReviewTextWarningDialog(
                kind: kind, minLength: model.page?.minLength ?? 0,
                proceed: kind == "duplicate" ? "ارسال با همین متن" : readyCount > 0 ? "ارسال \(readyCount.toPersianDigits()) دیدگاه آماده" : nil,
                onBack: {
                    ShkDialogCenter.shared.dismiss()
                    back()
                },
                onProceed: {
                    ShkDialogCenter.shared.dismiss()
                    if kind == "too_short" { trySend(skipShort: true) } else { Task { await model.send() } }
                },
                products: items.compactMap { $0.product?.title }
            )
        }
    }
}

// MARK: - فرم

private struct ReviewFormView: View {
    @ObservedObject var model: OrderReviewModel
    let fx: RewardFxState
    let page: OrderReviewPageDto
    @Environment(\.shkColors) private var colors
    @Environment(\.shkIsDark) private var isDark

    // پاداش تا الان / حداکثر (مثل totals سایت: کالاهای باز + پاداش کالاهای ثبت‌شده)؛ پاداش خاموش = بدون مبلغ
    private var totals: (pot: Int64, got: Int64) {
        var pot: Int64 = 0, got: Int64 = 0
        for r in model.rows {
            if let c = calcOf(page, r, model.drafts[r.productId]) {
                pot += c.pot
                got += c.sum
            } else if page.active, r.state == "done", let w = r.reward, hasPaidStatus(w.status) {
                pot += w.amount
                got += w.amount
            }
        }
        return (pot, got)
    }

    var body: some View {
        let t = totals
        let writable = model.writable
        let single = model.productId != nil
        ReviewHero(page: page, rows: model.rows, pot: t.pot, got: t.got, received: model.received)
        if !single {
            HStack(spacing: 0) {
                Text("کالاهای این سفارش").shkFont(14, .bold).foregroundColor(colors.onBackground).frame(maxWidth: .infinity, alignment: .leading)
                Text("\(writable.count.toPersianDigits()) کالا منتظر نظر شماست").shkFont(11).foregroundColor(colors.onSurfaceVariant)
            }
        }
        ForEach(model.rows, id: \.productId) { row in
            if writable.contains(where: { $0.productId == row.productId }) {
                let open = single || model.currentOpenId == row.productId
                ReviewItemForm(page: page, row: row, d: model.binding(row.productId), open: open, single: single, fx: fx) {
                    withAnimation(.easeInOut(duration: 0.25)) { model.openId = open ? 0 : row.productId }
                }
            } else {
                StaticItem(page: page, row: row, onReceived: model.confirmReceived)
            }
        }
        if page.active && page.boxBalance > 0 {
            HStack(spacing: 8) {
                RemixIcon(RemixIcons.Gift2Fill, tint: RewardGold, size: 20)
                Text("موجودی صندوق پاداش شما: \(toman(page.boxBalance))" + (page.boxMinCart > 0 ? "، قابل استفاده در خرید بالای \(toman(page.boxMinCart))" : ""))
                    .shkFont(12, lineHeight: 21).foregroundColor(colors.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(rewardGoldSoft(isDark)))
        }
    }
}

/// بالای صفحه: دعوت، زمان واریز و حلقه‌ی پیشرفت با شمارنده
private struct ReviewHero: View {
    let page: OrderReviewPageDto
    let rows: [OrderReviewRowDto]
    let pot: Int64
    let got: Int64
    let received: Bool
    @Environment(\.shkColors) private var colors

    var body: some View {
        let name = firstName(page)
        let early = rows.contains { $0.state == "early" }
        let release = page.order?.releaseAt?.toPersianDigits() ?? "پایان مهلت مرجوعی"
        SiteCard(contentPadding: .all(16)) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text((name.isEmpty ? "" : "\(name) عزیز، ") + (received ? "سفارش به دستتان رسید" : "سفارش شما تحویل شد"))
                        .shkFont(12).foregroundColor(colors.onSurfaceVariant)
                    Text(pot > 0 ? "نظرتان را بگویید، تا \(toman(pot)) پاداش بگیرید" : "نظرتان را درباره‌ی خریدتان بگویید")
                        .shkFont(16, .bold, lineHeight: 28).foregroundColor(colors.onSurface)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if pot > 0 { RewardRing(pot: pot, got: got) }
            }
            if pot > 0 {
                let note = !early ? "" : rows.contains { $0.state == "open" }
                    ? " (برای کالاهایی که هنوز در مهلت مرجوعی‌اند، بعد از \(release))"
                    : " و پایان مهلت مرجوعی سفارش (\(release))"
                paragraph("هر چه دیدگاهتان کامل‌تر باشد، پاداش بیشتری می‌گیرید. پاداش پس از تأیید دیدگاه\(note) به صندوق پاداش شما واریز می‌شود و در خریدهای بعدی قابل استفاده است.")
                if !early, let deadline = page.order?.deadline, !deadline.isBlankShk {
                    HStack(spacing: 4) {
                        RemixIcon(RemixIcons.TimeLine, tint: colors.onSurfaceVariant, size: 14)
                        Text("مهلت پاداش: تا \(deadline.toPersianDigits())").shkFont(11).foregroundColor(colors.onSurfaceVariant)
                    }
                    .padding(.top, 8)
                }
            } else if rows.allSatisfy({ $0.state == "expired" }) {
                paragraph("مهلت ثبت دیدگاه با پاداش برای این خرید تمام شده، ولی نظر شما به خریداران دیگر کمک می‌کند.")
            }
        }
    }

    private func paragraph(_ text: String) -> some View {
        Text(text).shkFont(12, lineHeight: 22).foregroundColor(colors.onSurfaceVariant)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8)
    }
}

private func firstName(_ page: OrderReviewPageDto) -> String {
    (page.userName ?? "").split(separator: " ").first.map(String.init) ?? ""
}

/// عددی که هنگام انیمیشن می‌شمارد
private struct CountingText: View, Animatable {
    var value: Double
    let color: Color
    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View { Text(formatTomanFa(Int64(value))).shkFont(16, .bold, lineHeight: 23).foregroundColor(color).lineLimit(1).minimumScaleFactor(0.7) }
}

private struct RewardRing: View {
    let pot: Int64
    let got: Int64
    @Environment(\.shkColors) private var colors
    @Environment(\.shkIsDark) private var isDark

    var body: some View {
        ZStack {
            Circle().stroke(colors.surfaceVariant, lineWidth: 9).padding(5)
            Circle()
                .trim(from: 0, to: pot > 0 ? min(1, CGFloat(got) / CGFloat(pot)) : 0)
                .stroke(LinearGradient(colors: [Color(argb: 0xFFFFC93C), RewardCoin], startPoint: .top, endPoint: .bottom), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(5)
                .opacity(got > 0 ? 1 : 0)
                .environment(\.layoutDirection, .leftToRight)
            VStack(spacing: 0) {
                Text("پاداش تا الان").shkFont(9, lineHeight: 13).foregroundColor(colors.onSurfaceVariant)
                CountingText(value: Double(got), color: rewardGoldText(isDark))
                Text("از \(formatTomanFa(pot))").shkFont(9, lineHeight: 13).foregroundColor(colors.onSurfaceVariant)
            }
            .padding(.horizontal, 14)
        }
        .frame(width: 112, height: 112)
        .animation(.easeInOut(duration: 0.7), value: got)
    }
}

private struct ProductThumb: View {
    let image: String?
    @Environment(\.shkColors) private var colors

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(colors.surfaceVariant)
            RemoteImage(image, contentScale: .crop).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .frame(width: 56, height: 56)
    }
}

private struct ItemTitle: View {
    let text: String?
    @Environment(\.shkColors) private var colors

    var body: some View {
        Text(text ?? "محصول").shkFont(13, .bold, lineHeight: 21).foregroundColor(colors.onSurface)
            .multilineTextAlignment(.leading).lineLimit(2).truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// بخش‌های پاداش‌دار یک فرم؛ بالا رفتن هر کدام = پاشش سکه
private struct PartLevels: Equatable {
    var levels: [Int]
    static let names = ["base", "long", "image", "pros", "cons", "suggest"]

    init(_ c: ReviewRewardCalc?) {
        guard let c, c.base else { levels = Array(repeating: 0, count: 6); return }
        levels = [1, c.long ? 1 : 0, c.images, c.pros ? 1 : 0, c.cons ? 1 : 0, c.suggest ? 1 : 0]
    }
}

/// کارت یک کالا با فرم کامل
private struct ReviewItemForm: View {
    let page: OrderReviewPageDto
    let row: OrderReviewRowDto
    @Binding var d: ReviewDraft
    let open: Bool
    let single: Bool
    let fx: RewardFxState
    let onToggle: () -> Void
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var fired = PartLevels(nil)
    @Environment(\.shkColors) private var colors
    @Environment(\.shkIsDark) private var isDark

    var body: some View {
        let calc = calcOf(page, row, d)
        let v = row.values
        SiteCard {
            HStack(spacing: 0) {
                ProductThumb(image: row.product?.image)
                Spacer().frame(width: 10)
                VStack(alignment: .leading, spacing: 5) {
                    ItemTitle(text: row.product?.title)
                    HStack(spacing: 0) {
                        if let calc {
                            RewardChip(text: "تا \(toman(calc.pot))", icon: RemixIcons.Gift2Line)
                            Spacer(minLength: 4)
                            Text("تا الان \(formatTomanFa(calc.sum))").shkFont(11, .bold).foregroundColor(colors.onSurfaceVariant)
                        } else {
                            RewardChip(text: "بدون پاداش", muted: true)
                        }
                    }
                }
                if !single {
                    Spacer().frame(width: 6)
                    RemixIcon(RemixIcons.ArrowDownSLine, contentDescription: open ? "بستن" : "باز کردن", tint: colors.onSurfaceVariant, size: 22)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { if !single { onToggle() } }

            if let calc {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3).fill(colors.surfaceVariant)
                        RoundedRectangle(cornerRadius: 3).fill(RewardCoin)
                            .frame(width: geo.size.width * (calc.pot > 0 ? min(1, CGFloat(calc.sum) / CGFloat(calc.pot)) : 0))
                    }
                }
                .frame(height: 5)
                .animation(.easeInOut(duration: 0.5), value: calc.sum)
                .padding(.top, 10)
            }

            if open {
                VStack(alignment: .leading, spacing: 16) {
                    if let calc { tipBox(calc) }
                    ratingField(calc)
                    contentField(calc)
                    tagField("نقاط قوت", "مثلاً دید در شب", tags: $d.pros, input: $d.proInput, color: SiteStatusColors.Success, amount: v?.pros ?? 0, got: calc.map { $0.base && $0.pros } ?? false, part: "pros")
                    tagField("نقاط ضعف", "مثلاً کوتاه بودن کابل", tags: $d.cons, input: $d.conInput, color: colors.error, amount: v?.cons ?? 0, got: calc.map { $0.base && $0.cons } ?? false, part: "cons")
                    imagesField(calc)
                    VStack(spacing: 8) {
                        head("خرید این کالا را به دیگران پیشنهاد می‌کنید؟", v?.suggest ?? 0, calc.map { $0.base && $0.suggest } ?? false, "suggest")
                        SuggestOption(text: "پیشنهاد می‌کنم", icon: RemixIcons.ThumbUpLine, color: SiteStatusColors.Success, selected: d.suggest == true) { d.suggest = d.suggest == true ? nil : true }
                        SuggestOption(text: "پیشنهاد نمی‌کنم", icon: RemixIcons.ThumbDownLine, color: colors.error, selected: d.suggest == false) { d.suggest = d.suggest == false ? nil : false }
                    }
                    if let calc, let v { rewardTable(calc, v) }
                    if !single && isReady(page, row, d) {
                        Button { d.include.toggle() } label: {
                            HStack(spacing: 8) {
                                RemixIcon(d.include ? RemixIcons.CheckboxFill : RemixIcons.CheckboxBlankLine, tint: d.include ? colors.primary : colors.outline, size: 20)
                                Text("این دیدگاه هم ارسال شود").shkFont(12).foregroundColor(colors.onSurface)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(SitePressStyle())
                    }
                }
                .padding(.top, 14)
            }
        }
        .onAppear { fired = PartLevels(calc) }
        // هر بخشی که تازه کامل شد → پاشش سکه از برچسب همان بخش
        .onChange(of: PartLevels(calc)) { now in
            if let v {
                let amounts = [v.base, v.longText, v.image, v.pros, v.cons, v.suggest]
                for i in 0..<6 where now.levels[i] > fired.levels[i] {
                    fx.burst("\(row.productId):\(PartLevels.names[i])", amount: amounts[i])
                }
            }
            fired = now
        }
        .onChange(of: pickerItems) { items in
            guard !items.isEmpty else { return }
            Task { await addImages(items) }
        }
    }

    /// عنوان یک بخش + برچسب پاداشش (جای پاشش سکه)
    private func head(_ label: String, _ amount: Int64, _ got: Bool, _ part: String, necessary: Bool = false, prefix: String? = nil) -> some View {
        HStack(spacing: 6) {
            (Text(label).foregroundColor(colors.onSurface) + Text(necessary ? " *" : "").foregroundColor(colors.primary))
                .shkFont(13, .bold, lineHeight: 21)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if amount > 0 { RewardPartBadge(amount: amount, got: got, prefix: prefix).rewardAnchor(fx, "\(row.productId):\(part)") }
        }
    }

    /// راهنمای قدم بعدی
    private func tipBox(_ calc: ReviewRewardCalc) -> some View {
        HStack(spacing: 8) {
            RemixIcon(calc.complete ? RemixIcons.TrophyFill : RemixIcons.LightbulbFlashFill, tint: calc.complete ? SiteStatusColors.Success : RewardCoin, size: 18)
            Text(calc.hint).shkFont(12, .medium, lineHeight: 21).foregroundColor(colors.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(calc.complete ? SiteStatusColors.Success.opacity(0.12) : rewardGoldSoft(isDark)))
    }

    private func ratingField(_ calc: ReviewRewardCalc?) -> some View {
        VStack(spacing: 0) {
            head("امتیاز شما به این کالا", row.values?.base ?? 0, calc?.base == true, "base", necessary: true)
            HStack(spacing: 0) {
                ForEach(1...5, id: \.self) { star in
                    let on = star <= d.rating
                    Button { d.rating = star } label: {
                        RemixIcon(on ? RemixIcons.StarFill : RemixIcons.StarLine, contentDescription: "\(star.toPersianDigits()) ستاره", tint: on ? ProductRatingStarColor : colors.outline, size: 36)
                            .scaleEffect(on ? 1 : 0.88)
                            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: on)
                            .frame(width: 50, height: 50)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SitePressStyle())
                }
            }
            .padding(.top, 6)
            Text(d.rating > 0 ? RatingTexts[d.rating] : "روی ستاره‌ها بزنید").shkFont(12).foregroundColor(colors.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity)
    }

    private func contentField(_ calc: ReviewRewardCalc?) -> some View {
        let longAmount = row.values?.longText ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            head("تجربه‌ی شما از این کالا", longAmount, calc.map { $0.base && $0.long } ?? false, "long", necessary: true)
            Spacer().frame(height: 8)
            SiteTextField(value: $d.content, placeholder: "مثلاً کیفیت ساخت، نصب، کارکرد بعد از چند روز استفاده و…", singleLine: false, minHeight: 110, maxLength: MAX_CONTENT)
            if let calc {
                ReviewTextMeter(length: calc.length, minLength: page.minLength, longLength: longAmount > 0 ? page.longLength : 0)
                let base = calc.length >= page.minLength
                HStack(spacing: 0) {
                    Text((base ? "✓ " : "") + "حداقل \(page.minLength.toPersianDigits()) حرف").shkFont(10)
                        .foregroundColor(base ? SiteStatusColors.Success : colors.onSurfaceVariant)
                    Spacer(minLength: 0)
                    if longAmount > 0 {
                        Text((calc.long ? "✓ " : "") + "\(page.longLength.toPersianDigits()) حرف: پاداش بیشتر").shkFont(10)
                            .foregroundColor(calc.long ? SiteStatusColors.Success : colors.onSurfaceVariant)
                    }
                }
                .padding(.top, 4)
            } else if row.state != "expired" && page.minLength > 0 {
                Text("حداقل \(page.minLength.toPersianDigits()) حرف").shkFont(10).foregroundColor(colors.onSurfaceVariant).padding(.top, 4)
            }
        }
    }

    /// نقاط قوت/ضعف به شکل برچسب (حداکثر ۵ مورد، هر کدام ۶۰ حرف)
    private func tagField(_ label: String, _ placeholder: String, tags: Binding<[String]>, input: Binding<String>, color: Color, amount: Int64, got: Bool, part: String) -> some View {
        let add = {
            let value = String(input.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(MAX_TAG_LENGTH))
            if !value.isEmpty && tags.wrappedValue.count < MAX_TAGS && !tags.wrappedValue.contains(value) {
                tags.wrappedValue.append(value)
                input.wrappedValue = ""
            }
        }
        return VStack(alignment: .leading, spacing: 8) {
            head(label, amount, got, part)
            if tags.wrappedValue.count < MAX_TAGS {
                HStack(spacing: 8) {
                    SiteTextField(value: input, placeholder: placeholder, onSubmit: add, maxLength: MAX_TAG_LENGTH)
                    Button(action: add) {
                        RemixIcon(RemixIcons.AddLine, contentDescription: "افزودن", tint: color, size: 20)
                            .frame(width: 46, height: 46)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color.opacity(0.12)))
                    }
                    .buttonStyle(SitePressStyle())
                }
            }
            if !tags.wrappedValue.isEmpty {
                FlowRow(spacing: 6, lineSpacing: 6) {
                    ForEach(tags.wrappedValue, id: \.self) { t in
                        Button { tags.wrappedValue.removeAll { $0 == t } } label: {
                            HStack(spacing: 5) {
                                Text(t).shkFont(12).foregroundColor(colors.onSurface).lineLimit(1).truncationMode(.tail).frame(maxWidth: 250)
                                RemixIcon(RemixIcons.CloseLine, contentDescription: "حذف", tint: color, size: 14)
                            }
                            .padding(.horizontal, 9).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.opacity(0.10)))
                        }
                        .buttonStyle(SitePressStyle())
                    }
                }
            }
        }
    }

    private func addImages(_ items: [PhotosPickerItem]) async {
        let maxCount = page.imageRules?.maxCount ?? 0
        for item in items {
            if maxCount > 0 && d.images.count >= maxCount {
                ShkToast.shared.show(reviewImageCountMessage(maxCount))
                break
            }
            guard let picked = try? await item.loadTransferable(type: Data.self) else { continue }
            let data = prepareReviewImage(picked, rules: page.imageRules)
            if let error = validateReviewImage(data, rules: page.imageRules) {
                ShkToast.shared.show(error)
            } else if !d.images.contains(data) {
                d.images.append(data)
            }
        }
        pickerItems = []
    }

    private func imagesField(_ calc: ReviewRewardCalc?) -> some View {
        let each = row.values?.image ?? 0
        let taken = calc?.images ?? 0
        let maxCount = page.imageRules?.maxCount ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            head("تصویر کالا", page.imageMax > 0 ? (taken > 0 ? Int64(taken) * each : each) : 0, calc?.base == true && taken > 0, "image", prefix: taken > 0 ? nil : "هر تصویر ")
            Text(reviewImageHint(page.imageRules)).shkFont(11, lineHeight: 18).foregroundColor(colors.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4).padding(.bottom, 8)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if maxCount <= 0 || d.images.count < maxCount {
                        PhotosPicker(selection: $pickerItems, matching: .images) {
                            VStack(spacing: 2) {
                                RemixIcon(RemixIcons.ImageAddLine, contentDescription: "افزودن تصویر", tint: colors.primary, size: 22)
                                Text("افزودن").shkFont(11).foregroundColor(colors.primary)
                            }
                            .frame(width: 76, height: 76)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(colors.primary.opacity(0.08)))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(colors.primary.opacity(0.35), lineWidth: 1))
                        }
                    }
                    ForEach(d.images, id: \.self) { data in
                        ZStack(alignment: .topLeading) {
                            if let image = UIImage(data: data) {
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: 76, height: 76)
                                    .background(colors.surfaceVariant)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            Button { d.images.removeAll { $0 == data } } label: {
                                ZStack {
                                    Circle().fill(Color.black.opacity(0.55))
                                    RemixIcon(RemixIcons.CloseLine, contentDescription: "حذف تصویر", tint: .white, size: 14)
                                }
                                .frame(width: 24, height: 24)
                            }
                            .padding(4)
                        }
                        .frame(width: 76, height: 76)
                    }
                }
            }
            if each > 0 && page.imageMax > 0 {
                Text("هر تصویر \(toman(each)) پاداش دارد، تا \(page.imageMax.toPersianDigits()) تصویر.").shkFont(11).foregroundColor(colors.onSurfaceVariant).padding(.top, 8)
            }
        }
    }

    /// «پاداش این دیدگاه»: ریز هر بخش با تیک بخش‌های کامل‌شده
    private func rewardTable(_ calc: ReviewRewardCalc, _ v: ReviewRewardValuesDto) -> some View {
        let lines: [(String, Int64, Bool)] = [
            ("امتیاز و متن کوتاه (پایه)", v.base, calc.base),
            ("متن کامل (\(page.longLength.toPersianDigits())+ حرف)", page.longLength > 0 ? v.longText : 0, calc.base && calc.long),
            ("تصویر (هر عدد، تا \(page.imageMax.toPersianDigits()))", v.image * Int64(calc.images > 0 ? calc.images : page.imageMax), calc.base && calc.images > 0),
            ("نقاط قوت", v.pros, calc.base && calc.pros),
            ("نقاط ضعف", v.cons, calc.base && calc.cons),
            ("پیشنهاد خرید", v.suggest, calc.base && calc.suggest),
        ].filter { $0.1 > 0 }
        return VStack(spacing: 8) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("پاداش این دیدگاه").shkFont(12, .bold).foregroundColor(colors.onSurface)
                    Text("از حداکثر \(toman(calc.pot))").shkFont(11).foregroundColor(colors.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(toman(calc.sum)).shkFont(16, .bold).foregroundColor(rewardGoldText(isDark))
            }
            ForEach(lines, id: \.0) { label, amount, got in
                HStack(spacing: 6) {
                    RemixIcon(got ? RemixIcons.CheckboxCircleFill : RemixIcons.CheckboxBlankCircleLine, tint: got ? SiteStatusColors.Success : colors.outline, size: 16)
                    Text(label).shkFont(12).foregroundColor(got ? colors.onSurface : colors.onSurfaceVariant).frame(maxWidth: .infinity, alignment: .leading)
                    Text(formatTomanFa(amount)).shkFont(12, .bold).foregroundColor(got ? SiteStatusColors.Success : colors.onSurfaceVariant)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(rewardGoldSoft(isDark).opacity(0.55)))
    }
}

/// کالایی که الان فرم ندارد: ثبت‌شده، مهلت‌گذشته یا هنوز تأیید دریافت نشده
private struct StaticItem: View {
    let page: OrderReviewPageDto
    let row: OrderReviewRowDto
    let onReceived: () -> Void

    var body: some View {
        SiteCard {
            HStack(spacing: 10) {
                ProductThumb(image: row.product?.image)
                VStack(alignment: .leading, spacing: 5) {
                    ItemTitle(text: row.product?.title)
                    if row.state == "early" {
                        SiteSecondaryButton(text: "تحویل گرفتم", onClick: onReceived, icon: RemixIcons.CheckboxCircleLine, height: 34, fontSize: 12)
                    } else if row.state == "done" {
                        DoneChip(reward: row.reward, release: page.order?.releaseAt?.toPersianDigits() ?? "پایان مهلت مرجوعی")
                    } else {
                        RewardChip(text: "مهلت پاداش تمام شده", muted: true)
                    }
                }
            }
        }
    }
}

private struct DoneChip: View {
    let reward: OrderReviewRewardDto?
    let release: String

    var body: some View {
        if let r = reward, r.amount > 0, r.status == "granted" {
            SiteStatusChip(text: "\(toman(r.amount)) واریز شد", color: SiteStatusColors.Success, icon: RemixIcons.CheckDoubleLine)
        } else if let r = reward, r.amount > 0, r.status == "pending" {
            RewardChip(text: "\(toman(r.amount)) " + (r.early ? "پس از \(release)" : "پس از تأیید"), icon: RemixIcons.TimeLine)
        } else {
            SiteStatusChip(text: "ثبت شده", color: SiteStatusColors.Success, icon: RemixIcons.CheckLine)
        }
    }
}

private struct SendBar: View {
    let readyCount: Int
    let readySum: Int64
    let minLength: Int
    let canSend: Bool
    let loading: Bool
    let onSend: () -> Void
    @Environment(\.shkColors) private var colors
    @Environment(\.shkIsDark) private var isDark

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text(readyCount == 0 ? "هنوز دیدگاهی آماده نیست" : readySum > 0 ? "\(toman(readySum)) پاداش" : "آماده‌ی ارسال")
                    .shkFont(13, .bold).foregroundColor(readyCount > 0 && readySum > 0 ? rewardGoldText(isDark) : colors.onSurface).lineLimit(1)
                Text(readyCount > 0 ? "\(readyCount.toPersianDigits()) دیدگاه آماده‌ی ارسال"
                     : minLength > 0 ? "امتیاز و حداقل \(minLength.toPersianDigits()) حرف بنویسید" : "امتیاز و متن دیدگاه را بنویسید")
                    .shkFont(11).foregroundColor(colors.onSurfaceVariant).lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SitePrimaryButton(
                text: readyCount > 1 ? "ارسال \(readyCount.toPersianDigits()) دیدگاه" : "ارسال دیدگاه", onClick: onSend,
                icon: RemixIcons.SendPlaneFill, enabled: canSend, loading: loading, height: 44, fillWidth: true
            )
            .frame(width: 158)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(colors.surface.ignoresSafeArea(edges: .bottom))
    }
}

// MARK: - «کالا به دستتان رسید؟» و پیام‌ها

private struct CenterHead: View {
    let icon: String
    let title: String
    let text: String
    @Environment(\.shkColors) private var colors

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(colors.primary.opacity(0.10))
                RemixIcon(icon, tint: colors.primary, size: 36)
            }
            .frame(width: 76, height: 76)
            Text(title).shkFont(18, .bold, lineHeight: 30).foregroundColor(colors.onBackground).multilineTextAlignment(.center).padding(.top, 14)
            Text(text).shkFont(13, lineHeight: 24).foregroundColor(colors.onSurfaceVariant).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
    }
}

private struct AskView: View {
    let page: OrderReviewPageDto
    let rows: [OrderReviewRowDto]
    let onYes: () -> Void
    let onNo: () -> Void
    @Environment(\.shkColors) private var colors

    var body: some View {
        CenterHead(
            icon: RemixIcons.TruckLine, title: "کالا به دستتان رسید؟",
            text: "سفارش \((page.order?.uuid ?? "").toPersianDigits()) ارسال شده است. اگر بسته را تحویل گرفته‌اید، همین حالا می‌توانید نظرتان را بنویسید."
        )
        ForEach(rows, id: \.productId) { row in
            SummaryRow(row: row, status: row.state == "early" ? "ارسال شده" : row.state == "done" ? "دیدگاه ثبت شده" : "مهلت پاداش تمام شده") {
                if let c = calcOf(page, row, nil) { RewardChip(text: "تا \(toman(c.pot))", icon: RemixIcons.Gift2Line) }
            }
        }
        SitePrimaryButton(text: "بله، تحویل گرفتم", onClick: onYes, icon: RemixIcons.CheckboxCircleLine, fillWidth: true)
        SiteSecondaryButton(text: "هنوز نرسیده", onClick: onNo, icon: RemixIcons.TimeLine, color: colors.onSurfaceVariant, fillWidth: true)
        if page.active {
            Text("پاداش دیدگاه بعد از پایان مهلت مرجوعی سفارش (\((page.order?.releaseAt ?? "").toPersianDigits())) واریز می‌شود، چون تا آن زمان امکان برگرداندن کالا را دارید.")
                .shkFont(12, lineHeight: 22).foregroundColor(colors.onSurfaceVariant).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
        }
    }
}

private struct WaitView: View {
    let notSent: Bool
    let rewarded: Bool
    let onReceived: () -> Void
    let onBack: () -> Void
    @Environment(\.shkColors) private var colors

    var body: some View {
        CenterHead(
            icon: RemixIcons.TruckLine, title: notSent ? "سفارش شما در حال آماده‌سازی است" : "منتظر نظر شما می‌مانیم",
            text: "بعد از دریافت کالا همین صفحه را دوباره باز کنید و نظرتان را بنویسید" + (rewarded ? " و پاداش بگیرید." : ".")
        )
        if !notSent { SitePrimaryButton(text: "تحویل گرفتم", onClick: onReceived, icon: RemixIcons.CheckboxCircleLine, fillWidth: true) }
        SiteSecondaryButton(text: "بازگشت", onClick: onBack, color: colors.onSurfaceVariant, fillWidth: true)
    }
}

private struct SummaryRow<Trailing: View>: View {
    let row: OrderReviewRowDto
    let status: String
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.shkColors) private var colors

    var body: some View {
        SiteCard {
            HStack(spacing: 10) {
                ProductThumb(image: row.product?.image)
                VStack(alignment: .leading, spacing: 4) {
                    ItemTitle(text: row.product?.title)
                    HStack(spacing: 4) {
                        Text(status).shkFont(11).foregroundColor(colors.onSurfaceVariant).frame(maxWidth: .infinity, alignment: .leading)
                        trailing()
                    }
                }
            }
        }
    }
}

// MARK: - تشکر

private struct ThanksView: View {
    let page: OrderReviewPageDto
    let rows: [OrderReviewRowDto]
    let next: OrderReviewRowDto?
    let onNext: (Int) -> Void
    let onOpenRewardBox: () -> Void
    let onBack: () -> Void
    @Environment(\.shkColors) private var colors
    @Environment(\.shkIsDark) private var isDark

    var body: some View {
        let name = firstName(page)
        let paid = rows.filter { $0.state == "done" && ($0.reward?.amount ?? 0) > 0 && hasPaidStatus($0.reward?.status) }
        let total = paid.reduce(Int64(0)) { $0 + ($1.reward?.amount ?? 0) }
        let pending = paid.filter { $0.reward?.status == "pending" }.reduce(Int64(0)) { $0 + ($1.reward?.amount ?? 0) }
        let early = paid.filter { $0.reward?.early == true }
        let approved = early.allSatisfy { $0.commentStatus == "publish" }
        let release = page.order?.releaseAt?.toPersianDigits() ?? "پایان مهلت مرجوعی"

        VStack(spacing: 0) {
            DrawnCheck()
            Text(name.isEmpty ? "ممنون!" : "ممنون \(name) عزیز!").shkFont(19, .bold, lineHeight: 32).foregroundColor(colors.onBackground).padding(.top, 10)
            Text((rows.count == 1 ? "دیدگاه شما ثبت شد و پس از بررسی منتشر می‌شود" : "دیدگاه کالاهای این سفارش ثبت شد. دیدگاه‌ها پس از بررسی منتشر می‌شوند")
                 + (total > 0 && early.isEmpty ? " و پاداش بعد از تأیید به صندوق پاداش شما واریز می‌شود." : "."))
                .shkFont(13, lineHeight: 24).foregroundColor(colors.onSurfaceVariant).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)

        if let next { nextCard(next) }
        if let g = page.googleUrl, g.hasPrefix("https://"), let url = URL(string: g) { googleCard(url) }

        if total > 0 {
            VStack(spacing: 0) {
                Text(rows.count == 1 ? "پاداش این دیدگاه" : "پاداش این سفارش").shkFont(12).foregroundColor(colors.onSurfaceVariant)
                Text(toman(total)).shkFont(20, .bold, lineHeight: 34).foregroundColor(rewardGoldText(isDark))
                Text(!early.isEmpty ? "واریز بعد از \(release)" + (approved ? "" : " و تأیید دیدگاه") : pending > 0 ? "\(toman(pending)) در انتظار تأیید" : "همه واریز شده")
                    .shkFont(12).foregroundColor(colors.onSurfaceVariant).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(rewardGoldSoft(isDark)))
        }

        // ---- پاداش زودهنگام: چه زمانی واریز می‌شود ----
        if !early.isEmpty {
            SiteCard {
                Text("پاداش چه زمانی واریز می‌شود؟").shkFont(13, .bold).foregroundColor(colors.onSurface)
                Text("سفارش شما هنوز در مهلت مرجوعی است و تا پایان آن می‌توانید کالا را برگردانید. برای همین پاداش بعد از پایان این مهلت و تأیید دیدگاه، به صندوق پاداش شما واریز می‌شود.")
                    .shkFont(12, lineHeight: 22).foregroundColor(colors.onSurfaceVariant).fixedSize(horizontal: false, vertical: true).padding(.vertical, 4)
                step(RemixIcons.CheckLine, "ثبت دیدگاه", "انجام شد", ok: true)
                step(approved ? RemixIcons.CheckLine : RemixIcons.Edit2Line, "تأیید دیدگاه", approved ? "انجام شد" : "در حال بررسی", ok: approved)
                step(RemixIcons.ShieldCheckLine, "پایان مهلت مرجوعی", release, ok: false)
                step(RemixIcons.Gift2Line, "واریز پاداش", "به صندوق پاداش", ok: false)
            }
        }

        if rows.count > 1 {
            ForEach(rows, id: \.productId) { row in
                SummaryRow(row: row, status: row.state != "done" ? "بدون دیدگاه" : row.commentStatus == "publish" ? "تأیید و منتشر شده" : "ثبت شد، در انتظار تأیید") {
                    if row.state == "done" && (row.reward?.amount ?? 0) > 0 { DoneChip(reward: row.reward, release: release) }
                }
            }
        }

        if total > 0 { SitePrimaryButton(text: "صندوق پاداش من", onClick: onOpenRewardBox, icon: RemixIcons.Gift2Line, fillWidth: true) }
        SiteSecondaryButton(text: "بازگشت", onClick: onBack, color: colors.onSurfaceVariant, fillWidth: true)
    }

    /// کالای بعدی همین سفارش
    private func nextCard(_ next: OrderReviewRowDto) -> some View {
        SiteCard(borderColor: RewardCoin.opacity(0.45)) {
            Text("یک کالای دیگر هم منتظر نظر شماست").shkFont(12).foregroundColor(colors.onSurfaceVariant)
            HStack(spacing: 10) {
                ProductThumb(image: next.product?.image)
                VStack(alignment: .leading, spacing: 5) {
                    ItemTitle(text: next.product?.title)
                    if let c = calcOf(page, next, nil) { RewardChip(text: "تا \(toman(c.pot))", icon: RemixIcons.Gift2Line) }
                }
            }
            .padding(.top, 8).padding(.bottom, 10)
            SitePrimaryButton(text: "ثبت نظر کالای بعدی", onClick: { onNext(next.productId) }, icon: RemixIcons.ChatNewLine, height: 42, fillWidth: true)
        }
    }

    /// امتیاز گوگل (بدون پاداش؛ در مرورگر باز می‌شود)
    private func googleCard(_ url: URL) -> some View {
        let blue = Color(argb: 0xFF4285F4)
        return SiteCard {
            HStack(spacing: 10) {
                RemixIcon(RemixIcons.GoogleFill, tint: blue, size: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text("در گوگل هم به ما امتیاز می‌دهید؟").shkFont(13, .bold, lineHeight: 21).foregroundColor(colors.onSurface)
                    Text("اگر مایل بودید، تجربه‌ی خریدتان از سیما حفاظ خزر را در گوگل هم بنویسید.")
                        .shkFont(11, lineHeight: 19).foregroundColor(colors.onSurfaceVariant).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer().frame(height: 10)
            SiteSecondaryButton(text: "امتیاز در گوگل", onClick: { UIApplication.shared.open(url) }, icon: RemixIcons.ExternalLinkLine, color: blue, height: 40, fillWidth: true)
        }
    }

    private func step(_ icon: String, _ title: String, _ text: String, ok: Bool) -> some View {
        let color = ok ? SiteStatusColors.Success : RewardGold
        return HStack(spacing: 8) {
            ZStack {
                Circle().fill(color.opacity(0.14))
                RemixIcon(icon, tint: color, size: 16)
            }
            .frame(width: 30, height: 30)
            Text(title).shkFont(12, .bold).foregroundColor(colors.onSurface).frame(maxWidth: .infinity, alignment: .leading)
            Text(text).shkFont(11).foregroundColor(colors.onSurfaceVariant)
        }
        .padding(.top, 8)
    }
}

/// تیک سبز که کشیده می‌شود (سایت: svg.ck)
private struct DrawnCheck: View {
    @State private var started = false

    private struct Tick: Shape {
        func path(in rect: CGRect) -> Path {
            let u = rect.width / 110
            var p = Path()
            p.move(to: CGPoint(x: 33 * u, y: 57 * u))
            p.addLine(to: CGPoint(x: 48 * u, y: 72 * u))
            p.addLine(to: CGPoint(x: 78 * u, y: 40 * u))
            return p
        }
    }

    var body: some View {
        let color = SiteStatusColors.Success
        let stroke = StrokeStyle(lineWidth: 4.6, lineCap: .round, lineJoin: .round)
        ZStack {
            Circle().fill(color.opacity(0.10)).padding(4)
            Circle().trim(from: 0, to: started ? 1 : 0).stroke(color, style: stroke).rotationEffect(.degrees(-90)).padding(4)
                .animation(.easeInOut(duration: 0.8).delay(0.1), value: started)
            Tick().trim(from: 0, to: started ? 1 : 0).stroke(color, style: stroke)
                .animation(.easeInOut(duration: 0.5).delay(0.7), value: started)
        }
        .frame(width: 84, height: 84)
        .environment(\.layoutDirection, .leftToRight)
        .onAppear { started = true }
    }
}

// ===================================================================================
// فقط عکس‌برداری CI (order-review:<حالت>): این صفحه ورود لازم دارد، پس با داده‌ی نمونه
// ===================================================================================

struct ScreenshotOrderReviewHost: View {
    let mode: String
    @StateObject private var model: OrderReviewModel

    init(mode: String) {
        self.mode = mode
        let sample = Self.sample(mode)
        _model = StateObject(wrappedValue: OrderReviewModel(
            productId: ["single", "burst", "rain", "thanks"].contains(mode) ? 1 : nil,
            load: { sample.map { .success($0) } ?? .error("sample") },
            submit: { _, _ in OrderReviewSubmitResponse(status: "error", code: nil, message: nil) }
        ))
    }

    var body: some View {
        OrderReviewContent(model: model, fx: model.fx, onBack: {}, onOpenRewardBox: {}, fxFixedTime: mode == "burst" ? 0.45 : mode == "rain" ? 0.7 : nil)
            .task {
                guard ["single", "burst"].contains(mode) else {
                    // باران سکه روی صفحه‌ی تشکر تا لحظه‌ی عکس تکرار می‌شود
                    while mode == "rain" && !Task.isCancelled {
                        model.fx.rain()
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                    }
                    return
                }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                var d = ReviewDraft()
                d.rating = 5
                d.content = "کیفیت تصویر در شب خیلی خوب است و نصبش هم راحت بود، راضی هستم."
                d.pros = ["دید در شب", "نصب آسان"]
                model.drafts[1] = d
                while mode == "burst" && !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    model.fx.burst("1:base", amount: 3000)
                }
            }
    }

    private static func sample(_ mode: String) -> OrderReviewPageDto? {
        let values = mode == "off" ? "null" : #"{"base":3000,"long_text":5000,"image":4000,"pros":1500,"cons":1500,"suggest":1000,"cap":0}"#
        func item(_ id: Int, _ title: String, _ state: String, _ reward: String = "null") -> String {
            let v = state == "done" || state == "expired" ? "null" : values
            return #"{"product":{"id":\#(id),"title":"\#(title)","slug":"p\#(id)","image":null},"state":"\#(state)","values":\#(v),"reward":\#(reward),"comment_status":"awaiting"}"#
        }
        let items: [String]
        switch mode {
        case "ask": items = [item(1, "آداپتور ۱۲ ولت دوربین مداربسته", "early")]
        case "thanks", "rain": items = [item(1, "دوربین مداربسته بولت ۵ مگاپیکسل", "done", #"{"amount":12000,"status":"pending","early":true}"#), item(2, "دستگاه ضبط هشت کاناله", "open")]
        case "expired": items = [item(1, "دوربین مداربسته بولت ۵ مگاپیکسل", "expired")]
        default: items = [
            item(1, "دوربین مداربسته بولت ۵ مگاپیکسل", "open"), item(2, "دستگاه ضبط هشت کاناله", "open"),
            item(3, "کابل شبکه", "done", #"{"amount":12000,"status":"pending","early":false}"#), item(4, "آداپتور ۱۲ ولت", "early"),
        ]
        }
        let json = #"""
        {"status":"ok","active":\#(mode != "off"),"user_name":"مشتری نمونه","order":{"uuid":"104512","delivered_at":"۲۰ آذر","deadline":"۲۰ دی","release_at":"۱۰ دی"},
         "google_url":"https://www.google.com/","min_length":20,"long_length":120,"image_max":3,
         "image_rules":{"max_count":5,"formats":["jpg","png","webp"],"max_kb":5120,"size_label":"5 مگابایت"},
         "items":[\#(items.joined(separator: ","))],"box_balance":45000,"box_min_cart":500000}
        """#
        return try? ShkJSON.decoder.decode(OrderReviewPageDto.self, from: Data(json.utf8))
    }
}
