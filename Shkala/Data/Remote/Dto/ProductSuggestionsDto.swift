import Foundation

// معادل data/remote/dto/ProductSuggestionsDto.kt اپ اندروید
/// «محصولات پیشنهادی» (GET api/v2/products/{slug}/suggestions) - همان داده‌ی پاپ‌آپ سایت بعد از افزودن به سبد.
/// سرور خودِ محصول، ناموجودها و (با توکن) محصولات داخل سبد کاربر را حذف کرده است.

struct ProductSuggestionsResponse: ShkDTO {
    let status: String
    let items: [ProductSuggestionDto]
    enum CodingKeys: String, CodingKey { case status, items }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = c.lenientString(.status) ?? ""
        items = c.lossyList(ProductSuggestionDto.self, .items) ?? []
    }
}

struct ProductSuggestionDto: Decodable, Equatable, Identifiable {
    let id: Int
    let uuid: String?
    let title: String
    let slug: String
    let image: String?
    let propNames: [String]
    let defaultInventoryId: Int
    let variants: [SuggestionVariantDto]

    enum CodingKeys: String, CodingKey {
        case id, uuid, title, slug, image, variants
        case propNames = "prop_names", defaultInventoryId = "default_inventory_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientInt(.id) ?? 0
        uuid = c.lenientString(.uuid)
        title = c.lenientString(.title) ?? ""
        slug = c.lenientString(.slug) ?? ""
        image = c.lenientString(.image)
        propNames = c.lossyList(String.self, .propNames) ?? []
        defaultInventoryId = c.lenientInt(.defaultInventoryId) ?? 0
        variants = c.lossyList(SuggestionVariantDto.self, .variants) ?? []
    }
}

struct SuggestionVariantDto: Decodable, Equatable {
    let inventoryId: Int
    let props: [SuggestionPropDto]
    let price: Int64
    let finalPrice: Int64
    let discountPercent: Int?
    let isPartnerPrice: Bool
    let stock: Int
    let min: Int
    let max: Int
    let inStock: Bool

    enum CodingKeys: String, CodingKey {
        case props, price, stock, min, max
        case inventoryId = "inventory_id", finalPrice = "final_price", discountPercent = "discount_percent"
        case isPartnerPrice = "is_partner_price", inStock = "in_stock"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inventoryId = c.lenientInt(.inventoryId) ?? 0
        props = c.lossyList(SuggestionPropDto.self, .props) ?? []
        price = c.lenientInt64(.price) ?? 0
        finalPrice = c.lenientInt64(.finalPrice) ?? 0
        discountPercent = c.lenientInt(.discountPercent)
        isPartnerPrice = c.lenientBool(.isPartnerPrice) ?? false
        stock = c.lenientInt(.stock) ?? 0
        min = c.lenientInt(.min) ?? 1
        max = c.lenientInt(.max) ?? 0
        inStock = c.lenientBool(.inStock) ?? false
    }
}

/// دکمه‌ی «محصولات پیشنهادی» صفحه‌ی محصول (product.suggestion_button در GET api/v2/products/{slug}) - همان دکمه‌ی سایت.
/// null = پیشنهاد قابل نمایشی نیست. style: ۱ = کارت روشن با تصاویر (+N)، ۴ = نوار رنگ اصلی (۱ تا ۲ پیشنهاد = معادله با «+»).
struct SuggestionButtonDto: Decodable, Equatable {
    let title: String
    let style: Int
    let count: Int
    let images: [SuggestionButtonImageDto]

    enum CodingKeys: String, CodingKey { case title, style, count, images }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.lenientString(.title) ?? ""
        style = c.lenientInt(.style) ?? 1
        count = c.lenientInt(.count) ?? 0
        images = c.lossyList(SuggestionButtonImageDto.self, .images) ?? []
    }
}

struct SuggestionButtonImageDto: Decodable, Equatable {
    let image: String?
    let title: String

    enum CodingKeys: String, CodingKey { case image, title }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        image = c.lenientString(.image)
        title = c.lenientString(.title) ?? ""
    }
}

struct SuggestionPropDto: Decodable, Equatable {
    let name: String
    let type: String
    let value: String
    let color: String?
    let image: String?

    enum CodingKeys: String, CodingKey { case name, type, value, color, image }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.lenientString(.name) ?? ""
        type = c.lenientString(.type) ?? ""
        value = c.lenientString(.value) ?? ""
        color = c.lenientString(.color)
        image = c.lenientString(.image)
    }
}
