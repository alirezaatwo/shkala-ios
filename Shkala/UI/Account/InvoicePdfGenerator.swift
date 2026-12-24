import UIKit
import QuickLook
import CoreImage

// ===================================================================================
// معادل ui/account/InvoicePdfGenerator.kt
// فاکتور PDF سفارش، با همان طرح برگه‌ی «فاکتور فروش» سایت (Components/Factor/SalesFactorSheet.vue)
// و همان اندازه‌های اپ اندروید (A4 عمودی ۵۹۵×۸۴۲).
// ===================================================================================

private let PAGE_WIDTH: CGFloat = 595
private let PAGE_HEIGHT: CGFloat = 842
private let MARGIN: CGFloat = 28
private let CONTENT_LEFT: CGFloat = MARGIN
private let CONTENT_RIGHT: CGFloat = PAGE_WIDTH - MARGIN
private let CONTENT_WIDTH: CGFloat = CONTENT_RIGHT - CONTENT_LEFT // 539
private let CONTENT_BOTTOM: CGFloat = PAGE_HEIGHT - MARGIN

private func hexColor(_ hex: UInt32) -> UIColor {
    UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

// رنگ‌های برگه‌ی سایت
private let BRAND_RED = hexColor(0xE60012)
private let TEXT_DARK = hexColor(0x1B1E24)
private let TEXT_LABEL = hexColor(0x636974)
private let TEXT_SUB = hexColor(0x666666)
private let BORDER_COLOR = hexColor(0xD9DDE3)
private let ROW_LINE = hexColor(0xE6E9EE)
private let HEADER_BG = hexColor(0xF1F3F6)

// اطلاعات ثابت خود فروشگاه - دقیقاً مطابق نمونه‌ی واقعی فاکتور سایت.
private enum SellerInfo {
    static let TITLE = "سیما حفاظ خزر | نظارت، امنیت، انرژی و تکنولوژی"
    static let PHONE = "01333234659"
    static let POSTAL_CODE = "4155740006"
    static let ADDRESS = "گیلان، رشت، رشتیان، بلوار شمسی‌پور، ابتدای خیابان احمدیان، فروشگاه سیما حفاظ خزر"
}

/** تراز متن (معادل Layout.Alignment اندروید در متن راست‌به‌چپ) */
private enum CellAlign { case normal, opposite, center }

enum InvoicePdfGenerator {

    /**
     * لوگو رو هر بار مستقیم از سایت می‌گیره (نه از فایلی که تو خود اپ
     * بسته‌بندی شده) - این‌جوری اگه روزی از پنل ادمین لوگو عوض بشه، بدون
     * نیاز به بیلد جدید اپ، خودکار به‌روز می‌شه. فقط اگه دانلود لوگو به هر
     * دلیلی (قطعی اینترنت و غیره) شکست بخوره، از نسخه‌ی پشتیبان داخل اپ استفاده می‌کنه.
     */
    static func generate(order: OrderDetailDto, logoUrl: String?) async throws -> URL {
        let logo = await fetchLogo(logoUrl)
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: PAGE_WIDTH, height: PAGE_HEIGHT))
        let data = renderer.pdfData { context in
            InvoiceDrawer(context: context, logo: logo).draw(order)
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("invoices", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("invoice-\(order.uuid).pdf")
        try data.write(to: file)
        return file
    }

    private static func fetchLogo(_ logoUrl: String?) async -> UIImage? {
        if let logoUrl, let url = URL(string: logoUrl) {
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            if let (data, _) = try? await URLSession.shared.data(for: request), let image = UIImage(data: data) {
                return image
            }
        }
        // نسخه‌ی پشتیبان (فقط اگه دانلود لوگوی واقعی ممکن نبود)
        return UIImage(named: "logo_invoice")
    }

    /** باز کردن PDF در نمایشگر سیستم (معادل ACTION_VIEW اندروید؛ اشتراک‌گذاری از دکمه‌ی همان نمایشگر) */
    @MainActor
    static func openOrSharePdf(_ file: URL) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              var top = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        let preview = QLPreviewController()
        let source = PdfPreviewSource(file: file)
        preview.dataSource = source
        objc_setAssociatedObject(preview, &PdfPreviewSource.key, source, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        top.present(preview, animated: true)
    }
}

private final class PdfPreviewSource: NSObject, QLPreviewControllerDataSource {
    static var key: UInt8 = 0
    let file: URL
    init(file: URL) { self.file = file }
    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { file as NSURL }
}

/** متن آماده‌ی رسم با ارتفاع محاسبه‌شده (معادل StaticLayout اندروید) */
private struct TextBlock {
    let text: NSAttributedString
    let width: CGFloat
    let height: CGFloat
}

/**
 * رسم فاکتور با همان طرح برگه‌ی سایت: سرتیتر با خط تیره/قرمز، کادر فروشنده و خریدار، جدول اقلام، QR نظرسنجی
 * سفارش و کادر جمع‌ها. اندازه‌ها = پیکسل چاپ سایت × ۰٫۷۵. اقلام زیاد خودکار به صفحه‌ی بعد می‌روند.
 */
private final class InvoiceDrawer {
    private let context: UIGraphicsPDFRendererContext
    private let logo: UIImage?
    private var y: CGFloat = MARGIN
    private var cg: CGContext { context.cgContext }

    init(context: UIGraphicsPDFRendererContext, logo: UIImage?) {
        self.context = context
        self.logo = logo
    }

    private func newPage() {
        context.beginPage()
        y = MARGIN
    }

    // MARK: ابزارهای رسم

    private func layout(_ text: String, _ width: CGFloat, _ size: CGFloat, bold: Bool = false, color: UIColor = TEXT_DARK, align: CellAlign = .normal) -> TextBlock {
        layout(NSAttributedString(string: text), width, size, bold: bold, color: color, align: align)
    }

    /** ویژگی‌های خودِ متن (مثل «تومان» کوچک) روی سبک پایه می‌مانند */
    private func layout(_ text: NSAttributedString, _ width: CGFloat, _ size: CGFloat, bold: Bool = false, color: UIColor = TEXT_DARK, align: CellAlign = .normal) -> TextBlock {
        let style = NSMutableParagraphStyle()
        style.baseWritingDirection = .rightToLeft
        style.alignment = align == .center ? .center : (align == .normal ? .right : .left)
        style.lineBreakMode = .byWordWrapping
        style.lineHeightMultiple = 1.15
        let full = NSRange(location: 0, length: text.length)
        let out = NSMutableAttributedString(string: text.string, attributes: [
            .font: ShkFont.uiYekan(size, bold ? .bold : .normal), .foregroundColor: color, .paragraphStyle: style,
        ])
        text.enumerateAttribute(Self.smallKey, in: full) { value, range, _ in
            guard value != nil else { return }
            out.addAttributes([.font: ShkFont.uiYekan(size * 0.82, bold ? .bold : .normal), .foregroundColor: hexColor(0x777777)], range: range)
        }
        let w = max(width, 10)
        let bounds = out.boundingRect(with: CGSize(width: w, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        return TextBlock(text: out, width: w, height: ceil(bounds.height))
    }

    private static let smallKey = NSAttributedString.Key("shkSmall")

    /** مبلغ با «تومان» کوچک و خاکستری */
    private func toman(_ amount: Int64) -> NSAttributedString {
        let s = NSMutableAttributedString(string: formatToman(amount))
        s.append(NSAttributedString(string: " تومان", attributes: [Self.smallKey: true]))
        return s
    }

    private func drawAt(_ b: TextBlock, _ right: CGFloat, _ top: CGFloat) {
        b.text.draw(with: CGRect(x: right - b.width, y: top, width: b.width, height: b.height + 1), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
    }

    private func fill(_ rect: CGRect, _ color: UIColor) {
        cg.setFillColor(color.cgColor)
        cg.fill(rect)
    }

    private func fillRound(_ rect: CGRect, _ color: UIColor) {
        cg.setFillColor(color.cgColor)
        cg.addPath(UIBezierPath(roundedRect: rect, cornerRadius: 7.5).cgPath)
        cg.fillPath()
    }

    private func strokeRound(_ rect: CGRect) {
        cg.setStrokeColor(BORDER_COLOR.cgColor)
        cg.setLineWidth(0.75)
        cg.addPath(UIBezierPath(roundedRect: rect, cornerRadius: 7.5).cgPath)
        cg.strokePath()
    }

    // MARK: بخش‌های برگه

    func draw(_ order: OrderDetailDto) {
        newPage()
        drawHead(order)
        drawParties(order)

        // مثل فاکتور کاربر سایت: ردیف‌ها فقط کالاهای ارسال‌شده/تحویل‌شده؛ جمع‌ها بدون کالاهای لغو و مرجوع
        let rows = order.consignments
            .filter { ["sent_to_customer", "direct_sent_to_customer", "delivered"].contains($0.status) }
            .flatMap(\.items)
            .filter { $0.status == "sent" || $0.status == "delivered" }
        drawItems(rows)
        drawBottom(order, order.consignments.flatMap(\.items).filter { $0.status != "cancelled" && $0.status != "returned" })
    }

    /** لوگو (راست)، «فاکتور فروش» (وسط)، تاریخ و شماره سفارش (چپ) + خط تیره با تکه‌ی قرمز */
    private func drawHead(_ order: OrderDetailDto) {
        let h: CGFloat = 38
        if let logo, logo.size.width > 0, logo.size.height > 0 {
            let scale = min(142 / logo.size.width, h / logo.size.height)
            let w = logo.size.width * scale
            let lh = logo.size.height * scale
            logo.draw(in: CGRect(x: CONTENT_RIGHT - w, y: y + (h - lh) / 2, width: w, height: lh))
        } else {
            let short = (SellerInfo.TITLE.components(separatedBy: "|").first ?? "").trimmingCharacters(in: .whitespaces)
            let l = layout(short, 142, 12, bold: true)
            drawAt(l, CONTENT_RIGHT, y + (h - l.height) / 2)
        }
        let title = layout("فاکتور فروش", 180, 15, bold: true, align: .center)
        drawAt(title, PAGE_WIDTH / 2 + 90, y + (h - title.height) / 2)

        // تاریخ عددی مثل سایت (عنصر دوم jalali_created_at)
        let dates = order.jalaliCreatedAt ?? []
        let date = (dates.count > 1 ? dates[1].stringValue : nil) ?? dates.first?.stringValue ?? ""
        let infoWidth: CGFloat = 150
        for (i, row) in [("تاریخ", date), ("شماره سفارش", order.uuid)].enumerated() {
            let top = y + 3 + CGFloat(i) * 17
            drawAt(layout(row.0, infoWidth, 8.6, color: TEXT_LABEL), CONTENT_LEFT + infoWidth, top)
            drawAt(layout(row.1.toPersianDigits(), infoWidth, 8.6, bold: true, align: .opposite), CONTENT_LEFT + infoWidth, top)
        }
        y += h + 12
        fill(CGRect(x: CONTENT_LEFT, y: y, width: CONTENT_WIDTH, height: 1.5), TEXT_DARK)
        fill(CGRect(x: CONTENT_RIGHT - 90, y: y, width: 90, height: 1.5), BRAND_RED)
        y += 1.5 + 13.5
    }

    private func drawParties(_ order: OrderDetailDto) {
        let address = order.address?["address"]?.objectValue ?? [:]
        func a(_ key: String) -> String { text(address[key]).trimmingCharacters(in: .whitespacesAndNewlines) }
        let receiver = "\(a("first_name")) \(a("last_name"))".trimmingCharacters(in: .whitespaces)
        let sendItem = text(order.sendMethod?["item"]?.objectValue?["name"])

        let seller = [
            ("عنوان", SellerInfo.TITLE),
            ("تلفن", SellerInfo.PHONE),
            ("کد پستی", SellerInfo.POSTAL_CODE),
            ("آدرس", SellerInfo.ADDRESS),
        ]
        let buyerName = order.buyer?.name.flatMap { $0.isBlankShk ? nil : $0 } ?? receiver
        let buyer: [(String, String)]
        if order.address?["type"]?.stringValue == "shop" {
            buyer = [
                ("نام", buyerName),
                ("تلفن", order.buyer?.phone ?? ""),
                ("روش ارسال", "دریافت حضوری"),
                ("نشانی دریافت", a("full_address")),
            ]
        } else {
            let state = a("state").replacingOccurrences(of: "استان", with: "").replacingOccurrences(of: "state", with: "").trimmingCharacters(in: .whitespaces)
            buyer = [
                ("نام", buyerName),
                ("کد ملی", order.buyer?.nationalNumber ?? ""),
                ("تلفن", a("phone")),
                ("کد پستی", a("postal_code")),
                ("روش ارسال", sendItem),
                ("آدرس", [state, a("city"), a("full_address")].filter { !$0.isBlankShk }.joined(separator: "، ")),
            ]
        }

        let gap: CGFloat = 10.5
        let cardWidth = (CONTENT_WIDTH - gap) / 2
        let padX: CGFloat = 10.5
        let labelWidth: CGFloat = 57
        let valueWidth = cardWidth - padX * 2 - labelWidth
        func values(_ rows: [(String, String)]) -> [(String, TextBlock)] {
            rows.filter { !$0.1.isBlankShk }.map { ($0.0, layout($0.1.toPersianDigits(), valueWidth, 8.6)) }
        }
        let s = values(seller)
        let b = values(buyer)
        let titleHeight: CGFloat = 20
        func height(_ rows: [(String, TextBlock)]) -> CGFloat { rows.reduce(9 + titleHeight + 7) { $0 + $1.1.height + 2 } }
        let cardHeight = max(height(s), height(b))

        func card(_ right: CGFloat, _ title: String, _ rows: [(String, TextBlock)]) {
            strokeRound(CGRect(x: right - cardWidth, y: y, width: cardWidth, height: cardHeight))
            var top = y + 9
            drawAt(layout(title, cardWidth - padX * 2, 10, bold: true), right - padX, top)
            top += titleHeight
            for (label, value) in rows {
                drawAt(layout(label, labelWidth, 8.6, color: TEXT_LABEL), right - padX, top)
                drawAt(value, right - padX - labelWidth, top)
                top += value.height + 2
            }
        }
        card(CONTENT_RIGHT, "فروشنده", s)
        card(CONTENT_LEFT + cardWidth, "خریدار", b)
        y += cardHeight + 13.5
    }

    // ستون‌ها از راست به چپ: عنوان و عرض (شرح کالا = باقی عرض)
    private let columns: [(title: String, width: CGFloat)] = [
        ("#", 22), ("شناسه محصول", 66), ("شرح کالا یا خدمات", CONTENT_WIDTH - 358), ("تعداد", 34),
        ("مبلغ واحد", 78), ("تخفیف کل", 78), ("مبلغ نهایی", 80),
    ]
    private let descIndex = 2
    private let discountIndex = 5

    private func drawItems(_ rows: [OrderConsignmentItemDto]) {
        // بالای بخش جدول در صفحه‌ی جاری (برای کادر دور)
        var top = y
        func header() {
            top = y
            let cells = columns.enumerated().map { i, c in
                layout(c.title, c.width - 8, 8.6, bold: true, align: i == descIndex ? .normal : .center)
            }
            let h = (cells.map(\.height).max() ?? 0) + 12
            fillRound(CGRect(x: CONTENT_LEFT, y: y, width: CONTENT_WIDTH, height: h), HEADER_BG)
            fill(CGRect(x: CONTENT_LEFT, y: y + h / 2, width: CONTENT_WIDTH, height: h / 2), HEADER_BG)
            drawCells(cells, y, h)
            y += h
        }
        func frame() { strokeRound(CGRect(x: CONTENT_LEFT, y: top, width: CONTENT_WIDTH, height: y - top)) }

        header()
        for (index, item) in rows.enumerated() {
            let count = Int64(item.count)
            let price = item.price ?? 0
            let discount = item.discount ?? 0
            let partner = (item.partnerDiscount ?? 0) * count
            let texts: [NSAttributedString] = [
                NSAttributedString(string: (index + 1).toPersianDigits()),
                NSAttributedString(string: (item.product?.uuid ?? "").toPersianDigits()),
                NSAttributedString(string: item.product?.title ?? item.title),
                NSAttributedString(string: item.count.toPersianDigits()),
                toman(price + discount),
                toman(discount * count),
                toman(price * count),
            ]
            let cells = texts.enumerated().map { i, t in
                layout(t, columns[i].width - 8, 8.6, bold: i == descIndex || i == texts.count - 1, align: i == descIndex ? .normal : .center)
            }
            // زیر شرح: ویژگی‌ها و گزینه‌ها؛ زیر تخفیف: سهم تخفیف همکاری
            var extras = (item.props ?? []).map { "\($0.name ?? ""): \($0.displayValue ?? "")" }
            for o in item.options ?? [] {
                let optionPrice = Int64(o.price ?? 0)
                let value = optionPrice > 0 ? "\(formatToman(optionPrice * count)) تومان" : "رایگان"
                extras.append("\(o.title ?? "") (\(item.count.toPersianDigits())×): \(value)")
            }
            var subs: [Int: TextBlock] = [:]
            if !extras.isEmpty {
                subs[descIndex] = layout(extras.joined(separator: "\n").toPersianDigits(), columns[descIndex].width - 8, 7.8, color: TEXT_SUB)
            }
            if partner > 0 {
                subs[discountIndex] = layout("شامل تخفیف همکاری: \(formatToman(partner))", columns[discountIndex].width - 8, 7.4, color: TEXT_SUB, align: .center)
            }
            let h = (cells.enumerated().map { $1.height + (subs[$0]?.height ?? 0) }.max() ?? 0) + 13
            if y + h > CONTENT_BOTTOM {
                frame()
                newPage()
                header()
            }
            fill(CGRect(x: CONTENT_LEFT, y: y - 0.375, width: CONTENT_WIDTH, height: 0.75), ROW_LINE)
            drawCells(cells, y, h, subs)
            y += h
        }
        frame()
        y += 10.5
    }

    private func drawCells(_ cells: [TextBlock], _ top: CGFloat, _ height: CGFloat, _ subs: [Int: TextBlock] = [:]) {
        var right = CONTENT_RIGHT
        for (i, cell) in cells.enumerated() {
            let sub = subs[i]
            let t = top + (height - cell.height - (sub?.height ?? 0)) / 2
            drawAt(cell, right - 4, t)
            if let sub { drawAt(sub, right - 4, t + cell.height) }
            right -= columns[i].width
        }
    }

    /** QR نظرسنجی (راست) و کادر جمع‌ها (چپ) + تشکر */
    private func drawBottom(_ order: OrderDetailDto, _ items: [OrderConsignmentItemDto]) {
        let price = items.reduce(Int64(0)) { $0 + ($1.price ?? 0) * Int64($1.count) }
        let discount = items.reduce(Int64(0)) { $0 + ($1.discount ?? 0) * Int64($1.count) }
        let partner = items.reduce(Int64(0)) { $0 + ($1.partnerDiscount ?? 0) * Int64($1.count) }
        let count = items.reduce(0) { $0 + $1.count }
        let tax = order.taxAmount ?? 0
        // هزینه‌ی ارسالی که در جمع حساب می‌شود (رایگان، پرداخت در محل و تحویل حضوری = ۰)
        let sendPrice = order.totalBill?.sendPrice ?? 0
        let code = amount(order.discountCode?["amount"])

        var rows: [(String, NSAttributedString, CGFloat)] = [("جمع کل (\(count.toPersianDigits()))", toman(price + discount), 8.6)]
        if discount > 0 { rows.append(("تخفیف کل", toman(discount), 8.6)) }
        if partner > 0 { rows.append(("شامل تخفیف همکاری", toman(partner), 7.8)) }
        if let send = order.sendMethod {
            let value: NSAttributedString
            if send["type"]?.stringValue != "post" {
                value = NSAttributedString(string: "دریافت حضوری")
            } else if isTruthy(send["free"]) {
                value = NSAttributedString(string: "رایگان")
            } else if send["price"] == nil || send["price"] == .null {
                value = NSAttributedString(string: "پرداخت در محل")
            } else {
                value = toman(sendPrice)
            }
            rows.append(("هزینه ارسال", value, 8.6))
        }
        if tax > 0 { rows.append(("مالیات ارزش افزوده", toman(tax), 8.6)) }
        if code > 0 { rows.append(("کسر کد تخفیف", toman(code), 8.6)) }

        let rowHeight: CGFloat = 16.5
        let totalHeight: CGFloat = 30
        let sumWidth: CGFloat = 232
        let sumHeight = 7.5 + CGFloat(rows.count) * rowHeight + 6 + totalHeight
        let reviewUrl = order.reviewUrl.flatMap { $0.isBlankShk ? nil : $0 }
        let qrSize: CGFloat = 84
        let reviewHeight: CGFloat = reviewUrl != nil ? qrSize + 21 : 0
        if y + max(sumHeight, reviewHeight) + 30 > CONTENT_BOTTOM { newPage() }

        // ---- جمع‌ها ----
        let sum = CGRect(x: CONTENT_LEFT, y: y, width: sumWidth, height: sumHeight)
        let totalTop = sum.maxY - totalHeight
        fillRound(CGRect(x: sum.minX, y: totalTop, width: sumWidth, height: totalHeight), HEADER_BG)
        fill(CGRect(x: sum.minX, y: totalTop, width: sumWidth, height: totalHeight / 2), HEADER_BG)
        strokeRound(sum)
        let inner = sumWidth - 21
        var top = y + 7.5
        for (label, value, size) in rows {
            drawAt(layout(label, inner, size, color: TEXT_LABEL), sum.maxX - 10.5, top)
            drawAt(layout(value, inner, size, align: .opposite), sum.maxX - 10.5, top)
            top += rowHeight
        }
        let totalLabel = layout("مبلغ پرداخت شده", inner, 10.5, bold: true)
        let totalY = totalTop + (totalHeight - totalLabel.height) / 2
        drawAt(totalLabel, sum.maxX - 10.5, totalY)
        drawAt(layout(toman(price + sendPrice + tax - code), inner, 10.5, bold: true, align: .opposite), sum.maxX - 10.5, totalY)

        // ---- نظرسنجی سفارش ----
        if let reviewUrl {
            let box = CGRect(x: sum.maxX + 10.5, y: y, width: CONTENT_RIGHT - sum.maxX - 10.5, height: reviewHeight)
            strokeRound(box)
            drawQr(reviewUrl, box.maxX - 10.5 - qrSize, box.minY + 10.5, qrSize)
            let textWidth = box.width - qrSize - 33
            let head = layout("کالا به دستتان رسید؟", textWidth, 11, bold: true)
            let body = layout("این کد را با دوربین گوشی اسکن کنید، نظرتان را بنویسید و پاداش بگیرید.", textWidth, 8.6, color: hexColor(0x555555))
            let t = box.midY - (head.height + 3 + body.height) / 2
            drawAt(head, box.maxX - qrSize - 22.5, t)
            drawAt(body, box.maxX - qrSize - 22.5, t + head.height + 3)
        }
        y += max(sumHeight, reviewHeight) + 15
        drawAt(layout("از خرید شما سپاسگزاریم", CONTENT_WIDTH, 9, color: TEXT_LABEL, align: .center), CONTENT_RIGHT, y)
    }

    /** QR برداری (مستطیل‌ها)، با حاشیه‌ی سفید ۲ خانه مثل سایت */
    private func drawQr(_ url: String, _ left: CGFloat, _ top: CGFloat, _ size: CGFloat) {
        guard let modules = qrModules(url), let n = modules.first?.count, n > 0 else { return }
        let cell = size / CGFloat(n + 4)
        cg.saveGState()
        // بدون ضدپله تا بین خانه‌ها خط مویی دیده نشود
        cg.setShouldAntialias(false)
        cg.setFillColor(UIColor.black.cgColor)
        for (r, row) in modules.enumerated() {
            var c = 0
            while c < n {
                if !row[c] { c += 1; continue }
                let start = c
                while c < n && row[c] { c += 1 }
                cg.fill(CGRect(x: left + CGFloat(start + 2) * cell, y: top + CGFloat(r + 2) * cell, width: CGFloat(c - start) * cell, height: cell))
            }
        }
        cg.restoreGState()
    }

    /** خانه‌های QR (true = سیاه) بدون حاشیه؛ iOS خودش QR می‌سازد، پس کتابخانه‌ای لازم نیست */
    private func qrModules(_ url: String) -> [[Bool]]? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(url.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage, let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 255, count: w * h)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let bitmap = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            bitmap.interpolationQuality = .none
            bitmap.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        func dark(_ r: Int, _ c: Int) -> Bool { pixels[r * w + c] < 128 }
        let rows = (0..<h).filter { r in (0..<w).contains { dark(r, $0) } }
        let cols = (0..<w).filter { c in (0..<h).contains { dark($0, c) } }
        guard let r0 = rows.first, let r1 = rows.last, let c0 = cols.first, let c1 = cols.last else { return nil }
        return (r0...r1).map { r in (c0...c1).map { dark(r, $0) } }
    }

    // MARK: خواندن مقدارهای JSON

    private func text(_ v: JSONValue?) -> String {
        switch v {
        case .string(let s): return s
        case .number(let n): return String(Int64(n))
        default: return ""
        }
    }

    private func amount(_ v: JSONValue?) -> Int64 {
        switch v {
        case .number(let n): return Int64(n)
        case .string(let s): return Int64(Double(s.replacingOccurrences(of: ",", with: "")) ?? 0)
        default: return 0
        }
    }

    private func isTruthy(_ v: JSONValue?) -> Bool {
        switch v {
        case .bool(let b): return b
        case .number(let n): return n != 0
        case .string(let s): return !s.isBlankShk && s != "0" && s != "false"
        default: return false
        }
    }

    private func formatToman(_ amount: Int64) -> String { formatTomanFa(amount) }
}
