import Foundation

// پاداش دیدگاه + «صندوق پاداش» (api_contract §25) - همه‌ی مبالغ به تومان
// معادل ReviewRewardDto.kt اپ اندروید

/// GET api/v2/review-rewards: خلاصه‌ی صندوق + کالاهای منتظر دیدگاه
struct ReviewRewardsResponse: ShkDTO {
    let status: String?
    // false = سیستم هیچ‌وقت روشن نشده؛ اپ فقط صفحه‌ی قدیمی «دیدگاه‌های من» را نشان می‌دهد
    let visible: Bool
    let active: Bool
    let summary: RewardBoxSummaryDto?
    let awaiting: [AwaitingReviewDto]
    enum CodingKeys: String, CodingKey { case status, visible, active, summary, awaiting }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = c.lenientString(.status)
        visible = c.lenientBool(.visible) ?? false
        active = c.lenientBool(.active) ?? false
        summary = try? c.decodeIfPresent(RewardBoxSummaryDto.self, forKey: .summary)
        awaiting = c.lossyList(AwaitingReviewDto.self, .awaiting) ?? []
    }
}

struct RewardBoxSummaryDto: ShkDTO {
    var balance: Int64 = 0
    var reserved: Int64 = 0
    var earned: Int64 = 0
    var used: Int64 = 0
    var expired: Int64 = 0
    var minCart: Int64 = 0
    var nextExpire: RewardNextExpireDto? = nil
    enum CodingKeys: String, CodingKey { case balance, reserved, earned, used, expired, minCart = "min_cart", nextExpire = "next_expire" }
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        balance = c.lenientInt64(.balance) ?? 0
        reserved = c.lenientInt64(.reserved) ?? 0
        earned = c.lenientInt64(.earned) ?? 0
        used = c.lenientInt64(.used) ?? 0
        expired = c.lenientInt64(.expired) ?? 0
        minCart = c.lenientInt64(.minCart) ?? 0
        nextExpire = try? c.decodeIfPresent(RewardNextExpireDto.self, forKey: .nextExpire)
    }
}

struct RewardNextExpireDto: ShkDTO {
    let amount: Int64
    let at: String?
    enum CodingKeys: String, CodingKey { case amount, at }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        amount = c.lenientInt64(.amount) ?? 0
        at = c.lenientString(.at)
    }
}

struct RewardProductDto: ShkDTO {
    let id: Int
    let title: String?
    let slug: String?
    let image: String?
    enum CodingKeys: String, CodingKey { case id, title, slug, image }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientInt(.id) ?? 0
        title = c.lenientString(.title)
        slug = c.lenientString(.slug)
        image = c.lenientString(.image)
    }
}

struct AwaitingReviewDto: ShkDTO {
    let product: RewardProductDto?
    let order: String?
    // حداکثر پاداش یک دیدگاه کامل؛ ۰ = بدون پاداش
    let reward: Int64
    let deadline: String?
    // صفحه‌ی خصوصی دیدگاه سفارش در سایت (در مرورگر باز می‌شود)
    let landing: String?
    enum CodingKeys: String, CodingKey { case product, order, reward, deadline, landing }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        product = try? c.decodeIfPresent(RewardProductDto.self, forKey: .product)
        order = c.lenientString(.order)
        reward = c.lenientInt64(.reward) ?? 0
        deadline = c.lenientString(.deadline)
        landing = c.lenientString(.landing)
    }
}

/// GET api/v2/review-rewards/box: ریز واریز و برداشت صندوق
struct RewardBoxLedgerResponse: ShkDTO {
    let status: String?
    let summary: RewardBoxSummaryDto?
    let credits: [RewardCreditDto]
    let pagination: SimplePaginationDto?
    // پاداش‌های منتظر پایان مهلت مرجوعی (§28)
    let early: [EarlyRewardDto]
    enum CodingKeys: String, CodingKey { case status, summary, credits, pagination, early }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = c.lenientString(.status)
        summary = try? c.decodeIfPresent(RewardBoxSummaryDto.self, forKey: .summary)
        credits = c.lossyList(RewardCreditDto.self, .credits) ?? []
        pagination = try? c.decodeIfPresent(SimplePaginationDto.self, forKey: .pagination)
        early = c.lossyList(EarlyRewardDto.self, .early) ?? []
    }
}

/** پاداش دیدگاه زودهنگام: بعد از پایان مهلت مرجوعی سفارش واریز می‌شود */
struct EarlyRewardDto: ShkDTO {
    let amount: Int64
    let releaseAt: String?
    let product: String?
    enum CodingKeys: String, CodingKey { case amount, product, releaseAt = "release_at" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        amount = c.lenientInt64(.amount) ?? 0
        releaseAt = c.lenientString(.releaseAt)
        product = c.lenientString(.product)
    }
}

struct RewardCreditDto: ShkDTO {
    let id: Int
    let at: String?
    // review / admin / refund / admin_decrease
    let source: String?
    let product: RewardProductDto?
    let order: String?
    let amount: Int64
    let remaining: Int64
    let expiresAt: String?
    // active / used / expired
    let status: String?
    let description: String?
    let admin: String?
    let spent: [RewardSpentDto]
    enum CodingKeys: String, CodingKey {
        case id, at, source, product, order, amount, remaining, status, description, admin, spent
        case expiresAt = "expires_at"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientInt(.id) ?? 0
        at = c.lenientString(.at)
        source = c.lenientString(.source)
        product = try? c.decodeIfPresent(RewardProductDto.self, forKey: .product)
        order = c.lenientString(.order)
        amount = c.lenientInt64(.amount) ?? 0
        remaining = c.lenientInt64(.remaining) ?? 0
        expiresAt = c.lenientString(.expiresAt)
        status = c.lenientString(.status)
        description = c.lenientString(.description)
        admin = c.lenientString(.admin)
        spent = c.lossyList(RewardSpentDto.self, .spent) ?? []
    }
}

struct RewardSpentDto: ShkDTO {
    let order: String?
    let amount: Int64
    // used / admin
    let status: String?
    let at: String?
    enum CodingKeys: String, CodingKey { case order, amount, status, at }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        order = c.lenientString(.order)
        amount = c.lenientInt64(.amount) ?? 0
        status = c.lenientString(.status)
        at = c.lenientString(.at)
    }
}

/// GET api/v2/products/{slug}/review-reward: مبالغ هر بخش فرم دیدگاه برای این کاربر
struct ProductReviewRewardDto: ShkDTO, Equatable {
    var status: String? = nil
    var eligible: Bool = false
    var reason: String? = nil
    var reasonLabel: String? = nil
    var isBuyer: Bool = false
    var values: ReviewRewardValuesDto? = nil
    var minLength: Int = 0
    var longLength: Int = 0
    var imageMax: Int = 0
    var boxBalance: Int64 = 0
    enum CodingKeys: String, CodingKey {
        case status, eligible, reason, values
        case reasonLabel = "reason_label", isBuyer = "is_buyer", minLength = "min_length"
        case longLength = "long_length", imageMax = "image_max", boxBalance = "box_balance"
    }
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = c.lenientString(.status)
        eligible = c.lenientBool(.eligible) ?? false
        reason = c.lenientString(.reason)
        reasonLabel = c.lenientString(.reasonLabel)
        isBuyer = c.lenientBool(.isBuyer) ?? false
        values = try? c.decodeIfPresent(ReviewRewardValuesDto.self, forKey: .values)
        minLength = c.lenientInt(.minLength) ?? 0
        longLength = c.lenientInt(.longLength) ?? 0
        imageMax = c.lenientInt(.imageMax) ?? 0
        boxBalance = c.lenientInt64(.boxBalance) ?? 0
    }
}

struct ReviewRewardValuesDto: ShkDTO, Equatable {
    var base: Int64 = 0
    var longText: Int64 = 0
    // برای هر تصویر
    var image: Int64 = 0
    var pros: Int64 = 0
    var cons: Int64 = 0
    var suggest: Int64 = 0
    // ۰ = بدون سقف
    var cap: Int64 = 0
    enum CodingKeys: String, CodingKey { case base, image, pros, cons, suggest, cap, longText = "long_text" }
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        base = c.lenientInt64(.base) ?? 0
        longText = c.lenientInt64(.longText) ?? 0
        image = c.lenientInt64(.image) ?? 0
        pros = c.lenientInt64(.pros) ?? 0
        cons = c.lenientInt64(.cons) ?? 0
        suggest = c.lenientInt64(.suggest) ?? 0
        cap = c.lenientInt64(.cap) ?? 0
    }
}

/// پاداش یک دیدگاه (لیست دیدگاه‌های من)
struct CommentRewardDto: ShkDTO {
    let amount: Int64
    // pending / granted / denied / none
    let status: String?
    let reason: String?
    // دیدگاه زودهنگام (§28): تاریخ واریز بعد از پایان مهلت مرجوعی
    let releaseAt: String?
    enum CodingKeys: String, CodingKey { case amount, status, reason, releaseAt = "release_at" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        amount = c.lenientInt64(.amount) ?? 0
        status = c.lenientString(.status)
        reason = c.lenientString(.reason)
        releaseAt = c.lenientString(.releaseAt)
    }
}

/// پاداش تخمینی دیدگاهِ تازه ثبت‌شده (منتظر تأیید مدیر)
struct SubmittedReviewRewardDto: ShkDTO {
    let amount: Int64
    let status: String?
    enum CodingKeys: String, CodingKey { case amount, status }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        amount = c.lenientInt64(.amount) ?? 0
        status = c.lenientString(.status)
    }
}

/// GET api/v2/payment-gateways › reward_box: قوانین استفاده از صندوق در پرداخت
struct RewardBoxRulesDto: ShkDTO, Equatable {
    var available: Int64 = 0
    var minCart: Int64 = 0
    var percent: Int64 = 100
    var maxAmount: Int64 = 0
    var withCoupon: Bool = true
    var hasCoupon: Bool = false
    var excludedGateways: [String] = []
    enum CodingKeys: String, CodingKey {
        case available, percent
        case minCart = "min_cart", maxAmount = "max_amount", withCoupon = "with_coupon"
        case hasCoupon = "has_coupon", excludedGateways = "excluded_gateways"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = c.lenientInt64(.available) ?? 0
        minCart = c.lenientInt64(.minCart) ?? 0
        percent = c.lenientInt64(.percent) ?? 100
        maxAmount = c.lenientInt64(.maxAmount) ?? 0
        withCoupon = c.lenientBool(.withCoupon) ?? true
        hasCoupon = c.lenientBool(.hasCoupon) ?? false
        excludedGateways = c.lossyList(String.self, .excludedGateways) ?? []
    }

    /// سقف قابل استفاده برای این مبلغ سبد - دقیقاً مثل RewardBox::limits سایت.
    /// - Parameter hasCoupon: وضعیت لحظه‌ای کد تخفیف در صفحه‌ی پرداخت
    func limits(total: Int64, hasCoupon: Bool) -> RewardBoxLimit {
        if available <= 0 || total <= 0 { return RewardBoxLimit(max: 0, reason: available <= 0 ? "empty" : nil) }
        if minCart > 0 && total < minCart { return RewardBoxLimit(max: 0, reason: "min_cart") }
        if hasCoupon && !withCoupon { return RewardBoxLimit(max: 0, reason: "coupon") }
        let byPercent = total * percent / 100
        var mx = byPercent
        if maxAmount > 0 { mx = Swift.min(mx, maxAmount) }
        mx = Swift.max(0, Swift.min(mx, available, total))
        var reason: String? = nil
        if mx < Swift.min(available, total) {
            reason = (maxAmount > 0 && maxAmount < byPercent) ? "max_amount" : "percent"
        }
        return RewardBoxLimit(max: mx, reason: reason)
    }
}

struct RewardBoxLimit: Equatable {
    let max: Int64
    let reason: String?
}
