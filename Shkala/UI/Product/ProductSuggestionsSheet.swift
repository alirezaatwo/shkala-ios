import SwiftUI

/**
 * معادل ui/product/ProductSuggestionsSheet.kt اپ اندروید
 * «محصولات پیشنهادی»: بعد از افزودن محصول به سبد (فقط اگر سرور پیشنهادی برگرداند) این شیت باز می‌شه.
 * هم‌طرح پاپ‌آپ سایت: کارت‌های افقی + «مشاهده محصول» + انتخاب تعداد (حداقل/حداکثر سفارش و موجودی واقعی)
 * + افزودن سریع؛ محصول چندتنوعی: نقطه‌های رنگ یا پنل انتخاب تنوع. چیزی خودکار به سبد اضافه نمی‌شه.
 */

/// وضعیت هر کارت: تنوع انتخاب‌شده، تعداد، در حال افزودن، تعداد افزوده‌شده
private struct SuggestionCardState: Equatable {
    var inventoryId: Int
    var count: Int
    var adding = false
    var added = 0
}

private extension ProductSuggestionDto {
    func variantOf(_ inventoryId: Int) -> SuggestionVariantDto? {
        variants.first { $0.inventoryId == inventoryId } ?? variants.first
    }

    /// none = یک تنوع، dots = فقط رنگ، field = پنل انتخاب
    var variantMode: String {
        if variants.count <= 1 { return "none" }
        if propNames.count == 1 && variants.allSatisfy({ $0.props.count == 1 && $0.props[0].type == "color" }) { return "dots" }
        return "field"
    }
}

private extension SuggestionVariantDto {
    var label: String { props.map(\.value).joined(separator: "، ") }
}

private func suggestionColor(_ hex: String?) -> Color? {
    guard let rgb = hexRGB(hex) else { return nil }
    return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
}

struct ProductSuggestionsSheet: View {
    let suggestions: [ProductSuggestionDto]
    let onDismiss: () -> Void
    let onOpenProduct: (String) -> Void
    let onOpenCart: () -> Void

    @ObservedObject private var cartViewModel = CartViewModel.shared
    @Environment(\.shkColors) private var colors
    @State private var cards: [Int: SuggestionCardState]
    @State private var panelItemId: Int? = nil

    /// initialPanelItemId فقط برای عکس‌برداری CI (پنل تنوع باز)
    init(suggestions: [ProductSuggestionDto], onDismiss: @escaping () -> Void, onOpenProduct: @escaping (String) -> Void, onOpenCart: @escaping () -> Void, initialPanelItemId: Int? = nil) {
        self.suggestions = suggestions
        self.onDismiss = onDismiss
        self.onOpenProduct = onOpenProduct
        self.onOpenCart = onOpenCart
        var initial: [Int: SuggestionCardState] = [:]
        for item in suggestions {
            if let v = item.variantOf(item.defaultInventoryId) {
                initial[item.id] = SuggestionCardState(inventoryId: v.inventoryId, count: v.min)
            }
        }
        _cards = State(initialValue: initial)
        _panelItemId = State(initialValue: initialPanelItemId)
    }

    private func current(_ item: ProductSuggestionDto) -> SuggestionVariantDto? {
        item.variantOf(cards[item.id]?.inventoryId ?? item.defaultInventoryId)
    }

    /// تعداد: از حداقل سفارش تا کمترین «حداکثر سفارش» و «موجودی واقعی» (سرور هم دوباره کنترل می‌کنه)
    private func setCount(_ item: ProductSuggestionDto, _ step: Int) {
        guard var card = cards[item.id], let v = current(item) else { return }
        card.count = min(max(card.count + step, v.min), max(v.max, v.min))
        cards[item.id] = card
    }

    private func selectVariant(_ item: ProductSuggestionDto, _ v: SuggestionVariantDto) {
        guard v.inStock, var card = cards[item.id] else { return }
        card.inventoryId = v.inventoryId
        card.count = v.min
        cards[item.id] = card
    }

    private func quickAdd(_ item: ProductSuggestionDto, onDone: (() -> Void)? = nil) {
        guard var card = cards[item.id], let v = current(item), !card.adding, v.inStock else { return }
        card.adding = true
        cards[item.id] = card
        let count = card.count
        cartViewModel.addToCart(inventoryId: v.inventoryId, count: count) { success, message in
            var now = cards[item.id] ?? card
            now.adding = false
            if success { now.added = now.count }
            cards[item.id] = now
            if success {
                onDone?()
            } else if let message {
                ShkToast.shared.show(message)
            }
        }
    }

    var body: some View {
        ZStack {
            if let id = panelItemId, let item = suggestions.first(where: { $0.id == id }), let card = cards[item.id], let cur = current(item) {
                SuggestionVariantPanel(
                    item: item,
                    card: card,
                    current: cur,
                    onSelect: { selectVariant(item, $0) },
                    onCount: { setCount(item, $0) },
                    onAdd: { quickAdd(item) { panelItemId = nil } },
                    onClose: { panelItemId = nil }
                )
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else {
                listContent.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: panelItemId)
        .padding(.top, 12)
    }

    private var listContent: some View {
        VStack(spacing: 0) {
            // سرتیتر: تیک سبز + «محصول به سبد خرید اضافه شد»
            HStack(spacing: 0) {
                RemixIcon(RemixIcons.CheckLine, tint: .white, size: 20)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(SiteStatusColors.Success))
                Spacer().frame(width: 10)
                Text("محصول به سبد خرید اضافه شد")
                    .shkFont(15, .bold)
                    .foregroundColor(colors.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onDismiss) {
                    RemixIcon(RemixIcons.CloseLine, contentDescription: "بستن", tint: colors.onSurface, size: 18)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(colors.surfaceVariant))
                }
                .buttonStyle(SitePressStyle())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            // عنوان بخش
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    RemixIcon(RemixIcons.Sparkling2Line, tint: colors.primary, size: 18)
                    Text("پیشنهاد ما برای تکمیل خریدتان").shkFont(14, .bold).foregroundColor(colors.onSurface)
                }
                Text("محصولاتی که معمولاً کنار این کالا لازم می‌شوند").shkFont(12).foregroundColor(colors.onSurfaceVariant)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(suggestions) { s in
                        if let card = cards[s.id], let cur = current(s) {
                            SuggestionCard(
                                item: s,
                                card: card,
                                current: cur,
                                onOpen: { onOpenProduct(s.slug) },
                                onSelect: { selectVariant(s, $0) },
                                onOpenPanel: { panelItemId = s.id },
                                onCount: { setCount(s, $0) },
                                onAdd: { quickAdd(s) }
                            )
                        }
                    }
                }
                .padding(.horizontal, 16)
            }

            // پایین: ادامه خرید / مشاهده سبد خرید (با تعداد اقلام سبد)
            let cartCount = cartViewModel.uiState.items.count
            HStack(spacing: 10) {
                SiteSecondaryButton(text: "ادامه خرید", onClick: onDismiss, color: colors.onSurfaceVariant)
                    .fixedSize()
                SitePrimaryButton(
                    text: cartCount > 0 ? "مشاهده سبد خرید (\(cartCount.toPersianDigits()))" : "مشاهده سبد خرید",
                    onClick: onOpenCart,
                    icon: RemixIcons.ShoppingBag3Line,
                    containerColor: SiteStatusColors.Success,
                    fillWidth: true
                )
            }
            .padding(16)
            Spacer(minLength: 0)
        }
    }
}

private struct SuggestionCard: View {
    let item: ProductSuggestionDto
    let card: SuggestionCardState
    let current: SuggestionVariantDto
    let onOpen: () -> Void
    let onSelect: (SuggestionVariantDto) -> Void
    let onOpenPanel: () -> Void
    let onCount: (Int) -> Void
    let onAdd: () -> Void

    @Environment(\.shkColors) private var colors

    var body: some View {
        let added = card.added > 0
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onOpen) {
                ZStack(alignment: .topLeading) {
                    colors.surfaceVariant
                    RemoteImage(item.image, contentDescription: item.title, contentScale: .crop)
                }
                .frame(width: 160, height: 160)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .topLeading) {
                    if let percent = current.discountPercent {
                        HStack(spacing: 0) {
                            Text(percent.toPersianDigits()).shkFont(11, .bold).foregroundColor(.white)
                            RemixIcon(RemixIcons.PercentFill, tint: .white, size: 11)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(colors.primary))
                        .padding(6)
                    }
                }
            }
            .buttonStyle(SitePressStyle())

            Button(action: onOpen) {
                Text(item.title)
                    .shkFont(12, .bold, lineHeight: 18)
                    .foregroundColor(colors.onSurface)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)
            }
            .buttonStyle(.plain)
            .padding(.top, 8)

            // تنوع
            variantArea
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 26)
                .padding(.top, 4)

            // قیمت
            VStack(alignment: .trailing, spacing: 0) {
                if current.discountPercent != nil {
                    Text(formatTomanFa(current.price))
                        .shkFont(11)
                        .strikethrough()
                        .foregroundColor(colors.onSurfaceVariant)
                }
                HStack(spacing: 0) {
                    if current.isPartnerPrice {
                        PartnerPriceTag()
                        Spacer().frame(width: 4)
                    }
                    Text(formatTomanFa(current.finalPrice)).shkFont(14, .bold).foregroundColor(colors.onSurface)
                    Text(" تومان").shkFont(10).foregroundColor(colors.onSurfaceVariant)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .bottomTrailing)
            .padding(.top, 4)

            // مشاهده محصول
            Button(action: onOpen) {
                HStack(spacing: 0) {
                    Text("مشاهده محصول").shkFont(12, .bold).foregroundColor(colors.primary)
                    RemixIcon(RemixIcons.ArrowLeftSLine, tint: colors.primary, size: 16)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(colors.primary.opacity(0.08)))
            }
            .buttonStyle(SitePressStyle())
            .padding(.top, 6)

            // افزودن سریع: انتخاب تعداد + افزودن (یا «N عدد در سبد شما»)
            if added {
                HStack(spacing: 4) {
                    RemixIcon(RemixIcons.CheckboxCircleFill, tint: SiteStatusColors.Success, size: 16)
                    Text("\(card.added.toPersianDigits()) عدد در سبد شما").shkFont(12, .bold).foregroundColor(SiteStatusColors.Success)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(SiteStatusColors.Success.opacity(0.12)))
                .padding(.top, 6)
                Spacer().frame(height: 16)
            } else {
                HStack(spacing: 6) {
                    ProductQuantityStepper(
                        quantity: card.count,
                        onIncrease: { onCount(1) },
                        onDecrease: { onCount(-1) },
                        height: 32,
                        increaseEnabled: card.count < current.max,
                        decreaseEnabled: card.count > current.min
                    )
                    SuggestionAddButton(text: "افزودن", loading: card.adding, showIcon: false, onClick: onAdd)
                        .frame(height: 32)
                }
                .padding(.top, 6)
                SuggestionLimitHint(card: card, current: current, maxText: "حداکثر \(current.max.toPersianDigits()) عدد قابل سفارش است")
            }
        }
        .padding(10)
        .frame(width: 180)
        .background(shape.fill(colors.surface))
        .overlay(shape.strokeBorder(added ? SiteStatusColors.Success.opacity(0.6) : colors.surfaceVariant, lineWidth: 1))
    }

    @ViewBuilder
    private var variantArea: some View {
        switch item.variantMode {
        case "dots":
            HStack(spacing: 6) {
                ForEach(Array(item.variants.prefix(7).enumerated()), id: \.offset) { _, v in
                    SuggestionColorDot(
                        color: suggestionColor(v.props.first?.color),
                        size: 20,
                        selected: v.inventoryId == card.inventoryId,
                        enabled: v.inStock,
                        onClick: { onSelect(v) }
                    )
                }
            }
        case "field":
            Button(action: onOpenPanel) {
                HStack(spacing: 0) {
                    if let dot = suggestionColor(current.props.first?.color) {
                        SuggestionColorDot(color: dot, size: 12)
                        Spacer().frame(width: 4)
                    }
                    Text(current.label.toPersianDigits())
                        .shkFont(11, .bold)
                        .foregroundColor(colors.onSurface)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(item.variants.count.toPersianDigits()) تنوع").shkFont(10).foregroundColor(colors.onSurfaceVariant)
                    RemixIcon(RemixIcons.ArrowDownSLine, tint: colors.onSurfaceVariant, size: 14)
                }
                .padding(.horizontal, 6)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(colors.surfaceVariant))
            }
            .buttonStyle(SitePressStyle())
        default:
            Color.clear
        }
    }
}

/// راهنمای سقف/کف تعداد زیر انتخابگر (ارتفاع ثابت تا کارت‌ها هم‌قد بمانند)
private struct SuggestionLimitHint: View {
    let card: SuggestionCardState
    let current: SuggestionVariantDto
    let maxText: String
    @Environment(\.shkColors) private var colors

    var body: some View {
        let isMax = card.count >= current.max
        let text = isMax ? maxText : (current.min > 1 ? "حداقل سفارش \(current.min.toPersianDigits()) عدد" : "")
        Text(text)
            .shkFont(10, lineHeight: 14)
            .foregroundColor(isMax ? ShkColors.SiteDanger : colors.onSurfaceVariant)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 16)
            .padding(.top, 2)
    }
}

private struct SuggestionAddButton: View {
    let text: String
    let loading: Bool
    var enabled: Bool = true
    var showIcon: Bool = true
    let onClick: () -> Void
    @Environment(\.shkColors) private var colors

    var body: some View {
        Button(action: { if enabled && !loading { onClick() } }) {
            HStack(spacing: 4) {
                if loading {
                    MaterialSpinner(color: .white, lineWidth: 2, size: 16)
                } else {
                    if showIcon { RemixIcon(RemixIcons.ShoppingCart2Line, tint: .white, size: 16) }
                    Text(text).shkFont(12, .bold).foregroundColor(.white).lineLimit(1).fixedSize()
                }
            }
            .padding(.horizontal, showIcon ? 8 : 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(enabled ? colors.primary : colors.surfaceVariant))
        }
        .buttonStyle(SitePressStyle())
        .disabled(!enabled || loading)
    }
}

private struct SuggestionColorDot: View {
    let color: Color?
    let size: CGFloat
    var selected = false
    var enabled = true
    var onClick: (() -> Void)? = nil
    @Environment(\.shkColors) private var colors

    var body: some View {
        let dot = Circle()
            .fill((color ?? .white).opacity(enabled ? 1 : 0.3))
            .padding(selected ? 3 : 1)
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(selected ? colors.primary : colors.outlineVariant, lineWidth: selected ? 2 : 1))
        if let onClick {
            Button(action: onClick) { dot }
                .buttonStyle(SitePressStyle())
                .disabled(!enabled)
        } else {
            dot
        }
    }
}

private struct SuggestionChipValue {
    let value: String
    let color: String?
    var available: Bool
}

/// پنل انتخاب تنوع (هم‌طرح پنل سایت): چیپ‌های ویژگی‌های اول + ردیف‌های ویژگی آخر با موجودی و قیمت
private struct SuggestionVariantPanel: View {
    let item: ProductSuggestionDto
    let card: SuggestionCardState
    let current: SuggestionVariantDto
    let onSelect: (SuggestionVariantDto) -> Void
    let onCount: (Int) -> Void
    let onAdd: () -> Void
    let onClose: () -> Void

    @Environment(\.shkColors) private var colors
    @State private var chips: [String: String] = [:]

    private var chipNames: [String] { Array(item.propNames.dropLast()) }
    private var rowName: String { item.propNames.last ?? "" }
    private var rows: [SuggestionVariantDto] {
        item.variants.filter { v in chips.allSatisfy { name, value in v.props.first { $0.name == name }?.value == value } }
    }

    private func rowProp(_ v: SuggestionVariantDto) -> SuggestionPropDto? {
        v.props.first { $0.name == rowName } ?? v.props.last
    }

    /// مقادیر یکتای یک ویژگی؛ «موجود» اگر حداقل یک تنوع موجود داشته باشد
    private func values(_ name: String) -> [SuggestionChipValue] {
        var list: [SuggestionChipValue] = []
        for v in item.variants {
            guard let p = v.props.first(where: { $0.name == name }) else { continue }
            if let i = list.firstIndex(where: { $0.value == p.value }) {
                list[i].available = list[i].available || v.inStock
            } else {
                list.append(SuggestionChipValue(value: p.value, color: p.color, available: v.inStock))
            }
        }
        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ZStack {
                    colors.surfaceVariant
                    RemoteImage(item.image, contentScale: .crop)
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Spacer().frame(width: 10)
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title).shkFont(13, .bold).foregroundColor(colors.onSurface).lineLimit(1)
                    Text("تنوع موردنظر را انتخاب کنید").shkFont(11).foregroundColor(colors.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onClose) {
                    RemixIcon(RemixIcons.CloseLine, contentDescription: "بستن", tint: colors.onSurface, size: 18)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(colors.surfaceVariant))
                }
                .buttonStyle(SitePressStyle())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(chipNames, id: \.self) { name in
                        Text("\(name):").shkFont(12, .bold).foregroundColor(colors.onSurfaceVariant)
                            .padding(.top, 8).padding(.bottom, 6)
                        FlowRow(spacing: 6, lineSpacing: 6) {
                            ForEach(values(name), id: \.value) { c in
                                chip(name: name, value: c.value, color: c.color, available: c.available)
                            }
                        }
                    }

                    Text("\(rowName):").shkFont(12, .bold).foregroundColor(colors.onSurfaceVariant)
                        .padding(.top, 10).padding(.bottom, 6)
                    VStack(spacing: 6) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, v in
                            row(v)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(maxHeight: 380)

            // پایین پنل: تعداد + جمع + افزودن به سبد
            HStack(spacing: 8) {
                ProductQuantityStepper(
                    quantity: card.count,
                    onIncrease: { onCount(1) },
                    onDecrease: { onCount(-1) },
                    height: 40,
                    increaseEnabled: card.count < current.max,
                    decreaseEnabled: card.count > current.min
                )
                VStack(spacing: 0) {
                    Text("جمع:").shkFont(10).foregroundColor(colors.onSurfaceVariant)
                    HStack(spacing: 0) {
                        Text(formatTomanFa(current.finalPrice * Int64(card.count))).shkFont(13, .bold).foregroundColor(colors.onSurface)
                        Text(" تومان").shkFont(10).foregroundColor(colors.onSurfaceVariant)
                    }
                }
                .frame(maxWidth: .infinity)
                SuggestionAddButton(text: "افزودن به سبد", loading: card.adding, enabled: current.inStock, onClick: onAdd)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(height: 40)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            SuggestionLimitHint(card: card, current: current, maxText: "حداکثر \(current.max.toPersianDigits()) عدد از این تنوع قابل سفارش است")
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 16)
            Spacer(minLength: 0)
        }
        .onAppear {
            // انتخاب‌های چیپ از تنوع فعلی
            var initial: [String: String] = [:]
            for name in chipNames {
                if let p = current.props.first(where: { $0.name == name }) { initial[name] = p.value }
            }
            chips = initial
        }
    }

    private func chip(name: String, value: String, color: String?, available: Bool) -> some View {
        let selected = chips[name] == value
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button(action: {
            chips[name] = value
            // اولین تنوع موجود از ردیف‌های جدید
            if let first = item.variants.first(where: { v in v.inStock && chips.allSatisfy { n, x in v.props.first { $0.name == n }?.value == x } }) {
                onSelect(first)
            }
        }) {
            HStack(spacing: 5) {
                if let c = suggestionColor(color) { SuggestionColorDot(color: c, size: 12) }
                Text(value.toPersianDigits())
                    .shkFont(12, selected ? .bold : .normal)
                    .strikethrough(!available)
                    .foregroundColor(selected ? colors.primary : colors.onSurface.opacity(available ? 1 : 0.4))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(shape.fill(selected ? colors.primary.opacity(0.1) : colors.surface))
            .overlay(shape.strokeBorder(selected ? colors.primary : colors.surfaceVariant, lineWidth: 1))
        }
        .buttonStyle(SitePressStyle())
        .disabled(!available)
    }

    private func row(_ v: SuggestionVariantDto) -> some View {
        let selected = v.inventoryId == card.inventoryId
        let prop = rowProp(v)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let tag: (String, Color) = !v.inStock ? ("ناموجود", ShkColors.SiteDanger)
            : (v.stock <= 5 ? ("فقط \(v.stock.toPersianDigits()) عدد", SiteStatusColors.Warning) : ("موجود", SiteStatusColors.Success))
        return Button(action: { onSelect(v) }) {
            HStack(spacing: 0) {
                // رادیو
                Circle()
                    .strokeBorder(selected ? colors.primary : colors.outlineVariant, lineWidth: selected ? 5 : 1.5)
                    .frame(width: 18, height: 18)
                Spacer().frame(width: 8)
                if let c = suggestionColor(prop?.color) {
                    SuggestionColorDot(color: c, size: 14)
                    Spacer().frame(width: 6)
                }
                Text((prop?.value ?? "").toPersianDigits())
                    .shkFont(13, .bold)
                    .foregroundColor(colors.onSurface.opacity(v.inStock ? 1 : 0.45))
                    .lineLimit(1)
                Spacer().frame(width: 6)
                Text(tag.0)
                    .shkFont(10, .bold)
                    .foregroundColor(tag.1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tag.1.opacity(0.12)))
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 0) {
                    if v.discountPercent != nil {
                        Text(formatTomanFa(v.price)).shkFont(10).strikethrough().foregroundColor(colors.onSurfaceVariant)
                    }
                    HStack(spacing: 0) {
                        Text(formatTomanFa(v.finalPrice)).shkFont(13, .bold).foregroundColor(colors.onSurface.opacity(v.inStock ? 1 : 0.45))
                        Text(" تومان").shkFont(10).foregroundColor(colors.onSurfaceVariant)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(shape.fill(selected ? colors.primary.opacity(0.06) : colors.surface))
            .overlay(shape.strokeBorder(selected ? colors.primary : colors.surfaceVariant, lineWidth: 1))
        }
        .buttonStyle(SitePressStyle())
        .disabled(!v.inStock)
    }
}
