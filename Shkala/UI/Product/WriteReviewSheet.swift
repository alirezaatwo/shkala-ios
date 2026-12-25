import SwiftUI
import PhotosUI

/// معادل validateReviewImage اندروید: فرمت و حجم طبق محدودیت‌های تنظیم‌شده‌ی مدیر (همان قانون سرور)
func validateReviewImage(_ data: Data, rules: ReviewImageRulesDto? = nil) -> String? {
    let formats = reviewImageFormats(rules)
    let format = isPngData(data) ? "png" : isJpegData(data) ? "jpg" : isWebpData(data) ? "webp" : isHeicData(data) ? "heic" : ""
    if !formats.contains(format) { return reviewImageInvalidMessage(rules) }
    if Double(data.count) / 1024 > Double(reviewImageMaxKb(rules)) { return reviewImageInvalidMessage(rules) }
    return nil
}

/// تفاوت اجباری iOS: HEIC وقتی سرور قبولش دارد همان‌طور فرستاده می‌شه؛ بقیه‌ی نوع‌ها (و HEIC در سرور بدون پشتیبانی) به JPG تبدیل می‌شن
func prepareReviewImage(_ picked: Data, rules: ReviewImageRulesDto?) -> Data {
    let heicAllowed = isHeicData(picked) && reviewImageFormats(rules).contains("heic")
    guard !isPngData(picked) && !isJpegData(picked) && !isWebpData(picked) && !heicAllowed, let image = UIImage(data: picked) else { return picked }
    var data = picked
    // تبدیل ممکنه حجم را از اصل عکس بیشتر کنه؛ کیفیت تا رسیدن به سقف حجم پایین میاد
    for quality in [0.9, 0.75, 0.6] {
        guard let jpg = image.jpegData(compressionQuality: quality) else { break }
        data = jpg
        if jpg.count <= reviewImageMaxKb(rules) * 1024 { break }
    }
    return data
}

/**
 * معادل ui/product/WriteReviewSheet.kt: شیت ثبت دیدگاه - امتیاز ستاره‌ای + متن + پیشنهاد خرید (بله/خیر).
 * فیلدهای «نقاط قوت/ضعف» به‌صورت متن آزاد (خط به خط). افزودن تصویر: مثل سایت فقط برای خریدار محصول.
 * (تفاوت اجباری iOS: عکس‌های HEIC گالری آیفون قبل از اعتبارسنجی به JPG تبدیل می‌شن)
 */
struct WriteReviewSheet: View {
    let isSubmitting: Bool
    let onDismiss: () -> Void
    // مثل سایت: بخش «افزودن تصویر کالای خریداری شده» فقط برای خریدار همین محصول نمایش داده می‌شه
    var canAttachImages: Bool = false
    /// (متن، امتیاز، پیشنهاد، نقاط قوت، نقاط ضعف، تصاویر)
    let onSubmit: (String, Int, Bool?, [String], [String], [Data]) -> Void
    // §25 پاداش دیدگاه: مبالغ هر بخش برای این کاربر (nil یا غیرواجد = فرم مثل قبل، بدون پاداش)
    var reward: ProductReviewRewardDto? = nil
    // §25 محدودیت تصاویر خریدار (تعداد/فرمت/حجم تنظیم مدیر؛ nil = jpg/png، ۲ مگ، بدون سقف)
    var imageRules: ReviewImageRulesDto? = nil
    // §30 آیا کاربر همین متن را برای کالای دیگری هم نوشته؟ (nil = بدون بررسی)
    var isDuplicateText: ((String) async -> Bool)? = nil

    @State private var checkingText = false
    @State private var textWarning: String? = nil
    @State private var content = ""
    @State private var rating = 5
    @State private var suggest: Bool? = nil
    @State private var strengthsText = ""
    @State private var weaknessText = ""
    @State private var selectedImages: [Data] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @Environment(\.shkColors) private var colors

    // ---- پاداش دیدگاه: محاسبه‌ی زنده دقیقاً مثل ReviewRewards::calculate سرور ----
    private var rewardValues: ReviewRewardValuesDto? { reward?.eligible == true ? reward?.values : nil }
    private var rewardCalc: ReviewRewardCalc? {
        guard let reward, let v = rewardValues else { return nil }
        return calcReviewReward(
            v: v, rules: reward, content: content, rating: rating,
            images: canAttachImages ? selectedImages.count : 0,
            pros: !strengthsText.isBlankShk, cons: !weaknessText.isBlankShk, suggest: suggest != nil,
            imagesAllowed: canAttachImages
        )
    }

    var body: some View {
        let rv = rewardValues
        let rc = rewardCalc
        VStack(spacing: 0) {
            SiteSheetHeader(title: "ثبت دیدگاه", onClose: onDismiss, icon: RemixIcons.ChatQuoteLine)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // ---- بنر پاداش: پاداش تا الان + راهنمای بخش بعدی ----
                    if let rc { ReviewRewardBanner(calc: rc) }

                    // ---- امتیاز ستاره‌ای ----
                    SiteCard {
                        HStack(spacing: 0) {
                            SiteFieldLabel(text: "امتیاز شما").frame(maxWidth: .infinity, alignment: .leading)
                            if let rv, let rc { RewardPartBadge(amount: rv.base, got: rc.base) }
                        }
                        HStack(spacing: 0) {
                            ForEach(1...5, id: \.self) { star in
                                Button { rating = star } label: {
                                    RemixIcon(star <= rating ? RemixIcons.StarFill : RemixIcons.StarLine,
                                              contentDescription: "امتیاز \(star)", tint: ProductRatingStarColor, size: 28)
                                        .frame(width: 40, height: 40)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(SitePressStyle())
                            }
                            Spacer()
                            Text("\(rating.toPersianDigits()) از ۵").shkFont(13, .bold).foregroundColor(colors.onSurface)
                        }
                    }

                    // ---- متن دیدگاه + نقاط قوت/ضعف ----
                    SiteCard {
                        if let rv, let rc, rv.longText > 0 {
                            RewardPartRow(label: "متن کامل (\(rc.rules.longLength.toPersianDigits())+ حرف)", amount: rv.longText, got: rc.base && rc.long)
                        }
                        SiteTextField(value: $content, label: "نظر شما", necessary: true, singleLine: false, minHeight: 100)
                        if let rc {
                            ReviewTextMeter(length: rc.length, minLength: rc.rules.minLength, longLength: rc.rules.longLength)
                        }
                        Spacer().frame(height: 12)
                        if let rv, let rc, rv.pros > 0 {
                            RewardPartRow(label: "نقاط قوت", amount: rv.pros, got: rc.base && rc.pros)
                        }
                        SiteTextField(value: $strengthsText, label: "نقاط قوت (اختیاری - هرکدام در یک خط)", leadingIcon: RemixIcons.AddLine, singleLine: false)
                        Spacer().frame(height: 12)
                        if let rv, let rc, rv.cons > 0 {
                            RewardPartRow(label: "نقاط ضعف", amount: rv.cons, got: rc.base && rc.cons)
                        }
                        SiteTextField(value: $weaknessText, label: "نقاط ضعف (اختیاری - هرکدام در یک خط)", leadingIcon: RemixIcons.SubtractLine, singleLine: false)
                    }

                    // ---- تصاویر کالای خریداری شده (فقط خریدار؛ فرمت/حجم/تعداد طبق تنظیم مدیر مثل سایت) ----
                    if canAttachImages { imagesCard }

                    // ---- پیشنهاد خرید (هر گزینه با کلیک دوباره برداشته می‌شه) ----
                    VStack(spacing: 8) {
                        if let rv, let rc, rv.suggest > 0 {
                            RewardPartRow(label: "پیشنهاد خرید", amount: rv.suggest, got: rc.base && rc.suggest)
                        }
                        SuggestOption(text: "این محصول را پیشنهاد می‌کنم", icon: RemixIcons.ThumbUpLine, color: SiteStatusColors.Success, selected: suggest == true) {
                            suggest = suggest == true ? nil : true
                        }
                        SuggestOption(text: "این محصول را پیشنهاد نمی‌کنم", icon: RemixIcons.ThumbDownLine, color: colors.error, selected: suggest == false) {
                            suggest = suggest == false ? nil : false
                        }
                    }

                    SitePrimaryButton(
                        text: "ارسال دیدگاه",
                        onClick: trySubmit,
                        icon: RemixIcons.SendPlane2Line,
                        enabled: !content.isBlankShk,
                        loading: isSubmitting || checkingText,
                        fillWidth: true
                    )
                    .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .padding(.top, 12)
        .siteDialog(isPresented: Binding(get: { textWarning != nil }, set: { if !$0 { textWarning = nil } })) {
            if let kind = textWarning {
                ReviewTextWarningDialog(
                    kind: kind, minLength: reward?.minLength ?? 0,
                    proceed: kind == "too_short" ? "ارسال بدون پاداش" : "ارسال با همین متن",
                    onBack: { textWarning = nil }, onProceed: submitNow
                )
            }
        }
        .onChange(of: pickerItems) { items in
            guard !items.isEmpty else { return }
            Task {
                let maxCount = imageRules?.maxCount ?? 0
                for item in items {
                    if maxCount > 0 && selectedImages.count >= maxCount {
                        ShkToast.shared.show(reviewImageCountMessage(maxCount))
                        break
                    }
                    guard let picked = try? await item.loadTransferable(type: Data.self) else { continue }
                    let data = prepareReviewImage(picked, rules: imageRules)
                    if let error = validateReviewImage(data, rules: imageRules) {
                        ShkToast.shared.show(error)
                    } else if !selectedImages.contains(data) {
                        selectedImages.append(data)
                    }
                }
                pickerItems = []
            }
        }
    }

    private func submitNow() {
        textWarning = nil
        let strengths = strengthsText.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let weakness = weaknessText.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // تصاویر فقط وقتی فرستاده می‌شن که بخش تصویر برای کاربر نمایش داده شده باشه
        onSubmit(content, rating, suggest, strengths, weakness, canAttachImages ? selectedImages : [])
    }

    // هشدار متن کوتاه/تکراری فقط وقتی به این دیدگاه پاداش تعلق می‌گیرد (مثل فرم سایت)
    private func trySubmit() {
        guard !checkingText, !isSubmitting else { return }
        guard let rc = rewardCalc else { return submitNow() }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        if rc.length < rc.rules.minLength {
            textWarning = "too_short"
            return
        }
        guard let check = isDuplicateText else { return submitNow() }
        checkingText = true
        Task {
            let duplicate = await check(content)
            checkingText = false
            if duplicate { textWarning = "duplicate" } else { submitNow() }
        }
    }

    private var imagesCard: some View {
        SiteCard {
            HStack(spacing: 6) {
                RemixIcon(RemixIcons.Image2Line, tint: colors.primary, size: 18)
                Text("افزودن تصویر کالای خریداری شده").shkFont(13, .bold).foregroundColor(colors.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let rv = rewardValues, let rc = rewardCalc, rv.image > 0, rc.rules.imageMax > 0 {
                    // هر تصویر (تا سقف تصویر پاداش‌دار)
                    RewardPartBadge(
                        amount: rc.images > 0 ? Int64(rc.images) * rv.image : rv.image,
                        got: rc.base && rc.images > 0,
                        prefix: rc.images > 0 ? nil : "هر تصویر "
                    )
                }
            }
            Text(reviewImageHint(imageRules))
                .shkFont(11).foregroundColor(colors.onSurfaceVariant)
                .padding(.top, 4).padding(.bottom, 10)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    // دکمه‌ی افزودن تصویر
                    PhotosPicker(selection: $pickerItems, matching: .images) {
                        VStack(spacing: 2) {
                            RemixIcon(RemixIcons.ImageAddLine, contentDescription: "افزودن تصویر", tint: colors.primary, size: 22)
                            Text("افزودن").shkFont(11).foregroundColor(colors.primary)
                        }
                        .frame(width: 72, height: 72)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(colors.primary.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(colors.primary.opacity(0.35), lineWidth: 1))
                    }
                    ForEach(Array(selectedImages.enumerated()), id: \.offset) { index, data in
                        ZStack(alignment: .topLeading) {
                            if let image = UIImage(data: data) {
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: 72, height: 72)
                                    .background(colors.surfaceVariant)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            // دکمه‌ی حذف تصویر (گوشه‌ی TopStart)
                            Button { selectedImages.remove(at: index) } label: {
                                ZStack {
                                    Circle().fill(Color.black.opacity(0.55))
                                    RemixIcon(RemixIcons.CloseLine, contentDescription: "حذف تصویر", tint: .white, size: 14)
                                }
                                .frame(width: 22, height: 22)
                            }
                            .padding(4)
                        }
                        .frame(width: 72, height: 72)
                    }
                }
            }
            if selectedImages.isEmpty {
                Text("هنوز موردی اضافه نشده است").shkFont(11).foregroundColor(colors.onSurfaceVariant).padding(.top, 8)
            }
        }
    }
}

/** هشدار متن کوتاه یا تکراری پیش از ارسال دیدگاه (فرم کالا و فرم سفارش) - متن‌ها عین ReviewTextWarning.vue سایت */
struct ReviewTextWarningDialog: View {
    let kind: String
    let minLength: Int
    // متن دکمه‌ی دوم؛ nil = فقط برگشت به متن
    let proceed: String?
    let onBack: () -> Void
    let onProceed: () -> Void
    // نام کالاها (فقط فرم چندکالایی)
    var products: [String] = []
    @Environment(\.shkColors) private var colors

    var body: some View {
        let short = kind == "too_short"
        let text = short
            ? "برای دریافت پاداش، متن باید حداقل \(minLength.toPersianDigits()) حرف باشد. به این متن پاداشی تعلق نمی‌گیرد."
            : "شما همین متن را برای کالای دیگری هم نوشته‌اید. تکرار یک متن ثابت باعث لغو پاداش می‌شود؛ بهتر است تجربه‌ی خودتان از همین کالا را با متنی متفاوت بنویسید."
        SiteDialogContent(
            title: short ? "متن دیدگاه کوتاه است" : "این متن تکراری است",
            icon: short ? RemixIcons.Edit2Line : RemixIcons.FileCopyLine,
            iconTint: short ? SiteStatusColors.Warning : colors.error,
            message: (products + [text]).joined(separator: "\n"),
            confirmText: short ? "ادامه‌ی نوشتن" : "تغییر متن",
            onConfirm: onBack,
            dismissText: proceed,
            onDismiss: onProceed
        )
    }
}

/** گزینه‌ی پیشنهاد/عدم پیشنهاد به‌شکل کارت قابل انتخاب */
struct SuggestOption: View {
    let text: String
    let icon: String
    let color: Color
    let selected: Bool
    let onClick: () -> Void
    @Environment(\.shkColors) private var colors

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: onClick) {
            HStack(spacing: 0) {
                RemixIcon(selected ? RemixIcons.CheckboxCircleFill : RemixIcons.CheckboxBlankCircleLine, tint: selected ? color : colors.outline, size: 20)
                Spacer().frame(width: 10)
                Text(text).shkFont(13, selected ? .bold : .medium).foregroundColor(colors.onSurface).frame(maxWidth: .infinity, alignment: .leading)
                RemixIcon(icon, tint: color, size: 18)
            }
            .padding(12)
            .background(shape.fill(selected ? color.opacity(0.08) : colors.surface))
            .overlay(shape.strokeBorder(selected ? color : .clear, lineWidth: 1))
            .animation(.easeInOut(duration: 0.2), value: selected)
        }
        .buttonStyle(SitePressStyle())
    }
}

// MARK: - §25 پاداش دیدگاه (معادل بخش پاداش WriteReviewSheet.kt)

/// نتیجه‌ی محاسبه‌ی زنده‌ی پاداش فرم
struct ReviewRewardCalc {
    let rules: ProductReviewRewardDto
    let length: Int
    let base: Bool
    let long: Bool
    let images: Int
    let pros: Bool
    let cons: Bool
    let suggest: Bool
    // پاداش فعلی (بعد از سقف)
    let sum: Int64
    // حداکثر پاداش این دیدگاه (بعد از سقف)
    let pot: Int64
    let hint: String
    let complete: Bool
}

/// طول متن مثل سرور (mb_strlen): فاصله‌های پشت‌سرهم یکی و دو سر حذف؛ شمارش بر اساس کاراکتر یونیکد
func reviewTextLength(_ content: String) -> Int {
    content.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .unicodeScalars.count
}

/// محاسبه مثل ReviewRewards::calculate سرور + متن راهنما مثل صفحه‌ی دیدگاه سفارش سایت (/rv)
func calcReviewReward(
    v: ReviewRewardValuesDto, rules: ProductReviewRewardDto, content: String, rating: Int,
    images: Int, pros: Bool, cons: Bool, suggest: Bool, imagesAllowed: Bool
) -> ReviewRewardCalc {
    let len = reviewTextLength(content)
    let base = rating >= 1 && len >= rules.minLength
    let long = rules.longLength > 0 && len >= rules.longLength
    let img = min(images, rules.imageMax)
    let cap: (Int64) -> Int64 = { x in v.cap > 0 ? min(x, v.cap) : x }
    var sum: Int64 = 0
    if base {
        sum = v.base
        if long { sum += v.longText }
        if img > 0 { sum += Int64(img) * v.image }
        if pros { sum += v.pros }
        if cons { sum += v.cons }
        if suggest { sum += v.suggest }
    }
    let imagePot: Int64 = imagesAllowed ? v.image * Int64(rules.imageMax) : 0
    let pot = cap(v.base + (rules.longLength > 0 ? v.longText : 0) + imagePot + v.pros + v.cons + v.suggest)
    let t: (Int64) -> String = { "\(formatTomanFa($0)) تومان" }
    var hint: String? = nil
    if rating < 1 {
        hint = "به کالا امتیاز ستاره‌ای بدهید تا پاداش پایه فعال شود."
    } else if !base {
        hint = "فقط \((rules.minLength - len).toPersianDigits()) حرف دیگر بنویسید تا \(t(v.base)) پاداش پایه فعال شود."
    } else if imagesAllowed && v.image > 0 && img < rules.imageMax {
        hint = "با افزودن \(img > 0 ? "یک تصویر دیگر" : "تصویر از کالا")، \(t(v.image)) بیشتر می‌گیرید."
    } else if v.longText > 0 && rules.longLength > 0 && !long {
        hint = "\((rules.longLength - len).toPersianDigits()) حرف دیگر بنویسید و \(t(v.longText)) بیشتر بگیرید."
    } else if v.pros > 0 && !pros {
        hint = "یک نقطه‌ی قوت بنویسید: \(t(v.pros)) بیشتر."
    } else if v.cons > 0 && !cons {
        hint = "یک نقطه‌ی ضعف هم بنویسید: \(t(v.cons)) بیشتر."
    } else if v.suggest > 0 && !suggest {
        hint = "بگویید خرید این کالا را پیشنهاد می‌کنید یا نه: \(t(v.suggest)) بیشتر."
    }
    return ReviewRewardCalc(
        rules: rules, length: len, base: base, long: long, images: img, pros: pros, cons: cons, suggest: suggest,
        sum: cap(sum), pot: pot,
        hint: hint ?? "عالی! دیدگاه شما کامل است و حداکثر پاداش را می‌گیرد.",
        complete: hint == nil
    )
}

/// بنر طلایی بالای فرم: پاداش تا الان از حداکثر + راهنمای بخش بعدی
private struct ReviewRewardBanner: View {
    let calc: ReviewRewardCalc
    @Environment(\.shkColors) private var colors
    @Environment(\.shkIsDark) private var isDark

    var body: some View {
        let gold = rewardGoldText(isDark)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                RemixIcon(RemixIcons.CopperCoinFill, tint: RewardCoin, size: 26)
                Spacer().frame(width: 10)
                VStack(alignment: .leading, spacing: 0) {
                    Text("نظرتان را بگویید، تا \(formatTomanFa(calc.pot)) تومان پاداش بگیرید")
                        .shkFont(13, .bold, lineHeight: 21)
                        .foregroundColor(colors.onSurface)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("پاداش پس از تأیید دیدگاه به صندوق پاداش شما واریز می‌شود.")
                        .shkFont(11, lineHeight: 18)
                        .foregroundColor(colors.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Spacer().frame(width: 8)
                VStack(spacing: 0) {
                    Text("پاداش شما تا الان").shkFont(10).foregroundColor(colors.onSurfaceVariant)
                    Text(formatTomanFa(calc.sum)).shkFont(17, .bold).foregroundColor(gold)
                }
            }
            HStack(spacing: 0) {
                RemixIcon(calc.complete ? RemixIcons.CheckboxCircleFill : RemixIcons.LightbulbFlashLine,
                          tint: calc.complete ? SiteStatusColors.Success : gold, size: 16)
                Spacer().frame(width: 6)
                Text(calc.hint).shkFont(11, lineHeight: 18).foregroundColor(colors.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(colors.surface.opacity(0.7)))
            .padding(.top, 10)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(rewardGoldSoft(isDark)))
        .overlay(shape.strokeBorder(RewardCoin.opacity(0.35), lineWidth: 1))
    }
}

/// برچسب پاداش یک بخش: «+۵٬۰۰۰ تومان» یا تیک‌خورده وقتی گرفته شده
struct RewardPartBadge: View {
    let amount: Int64
    let got: Bool
    var prefix: String? = nil
    @Environment(\.shkIsDark) private var isDark

    var body: some View {
        let fg = got ? SiteStatusColors.Success : rewardGoldText(isDark)
        HStack(spacing: 3) {
            RemixIcon(got ? RemixIcons.CheckLine : RemixIcons.CopperCoinFill, tint: got ? fg : RewardCoin, size: 13)
            Text((prefix ?? (got ? "" : "+")) + "\(formatTomanFa(amount)) تومان")
                .shkFont(11, .bold).foregroundColor(fg).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(got ? SiteStatusColors.Success.opacity(0.12) : rewardGoldSoft(isDark)))
    }
}

/// ردیف عنوان کوچک + برچسب پاداش بالای یک فیلد
private struct RewardPartRow: View {
    let label: String
    let amount: Int64
    let got: Bool
    @Environment(\.shkColors) private var colors

    var body: some View {
        HStack(spacing: 0) {
            Text(label).shkFont(11).foregroundColor(colors.onSurfaceVariant).frame(maxWidth: .infinity, alignment: .leading)
            RewardPartBadge(amount: amount, got: got)
        }
        .padding(.bottom, 6)
    }
}

/// شمارنده‌ی طول متن: حداقل برای پاداش پایه و طول «متن کامل»
struct ReviewTextMeter: View {
    let length: Int
    let minLength: Int
    let longLength: Int
    @Environment(\.shkColors) private var colors

    var body: some View {
        let target = max(longLength, minLength, 1)
        let progress = min(max(CGFloat(length) / CGFloat(target), 0), 1)
        let color: Color = (longLength > 0 && length >= longLength) ? SiteStatusColors.Success
            : (length >= minLength ? RewardCoin : colors.outline)
        HStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(colors.surfaceVariant)
                    RoundedRectangle(cornerRadius: 3).fill(color).frame(width: geo.size.width * progress)
                }
            }
            .frame(height: 5)
            Text("\(length.toPersianDigits()) / \(target.toPersianDigits()) حرف")
                .shkFont(10).foregroundColor(colors.onSurfaceVariant)
        }
        .padding(.top, 8)
    }
}
