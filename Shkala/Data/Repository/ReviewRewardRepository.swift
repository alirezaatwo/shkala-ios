import Foundation

/// پاداش دیدگاه و «صندوق پاداش» (api_contract §25) - معادل data/ReviewRewardRepository.kt
struct ReviewRewardRepository {

    /// خلاصه‌ی صندوق + کالاهای منتظر دیدگاه
    func getOverview() async -> ApiResult<ReviewRewardsResponse> {
        do {
            let r = try await ApiService.getReviewRewards()
            if r.isSuccessful, let body = r.body { return .success(body) }
            return .error("دریافت اطلاعات پاداش‌ها با خطا مواجه شد.")
        } catch {
            return .error("خطا در اتصال به اینترنت.")
        }
    }

    /// کالاهای قابل دیدگاه یک سفارش (فرم بومی §29)
    func getOrderReview(_ uuid: String) async -> ApiResult<OrderReviewPageDto> {
        do {
            let r = try await ApiService.getOrderReview(uuid)
            if r.isSuccessful, let body = r.body { return .success(body) }
            return .error(r.code == 404 ? "این سفارش برای ثبت دیدگاه پیدا نشد." : "دریافت اطلاعات سفارش با خطا مواجه شد.")
        } catch {
            return .error("خطا در اتصال به اینترنت.")
        }
    }

    /// ثبت دیدگاه یک کالای سفارش. status = ok یا error (با code و message سرور)؛
    /// code = network یعنی پاسخی از سرور نرسیده و ارسال بقیه‌ی کالاها هم متوقف می‌شود.
    func submitOrderReview(_ uuid: String, productId: Int, parts: [MultipartPart]) async -> OrderReviewSubmitResponse {
        do {
            let r = try await ApiService.submitOrderReview(uuid, productId: productId, parts: parts)
            if r.isSuccessful, let body = r.body { return body }
            let parsed = r.errorBody.flatMap { try? ShkJSON.decoder.decode(OrderReviewSubmitResponse.self, from: $0) }
            return OrderReviewSubmitResponse(status: "error", code: parsed?.code, message: parsed?.message ?? "خطا در ثبت دیدگاه (کد \(r.code))")
        } catch {
            return OrderReviewSubmitResponse(status: "error", code: "network", message: "خطا در اتصال به اینترنت؛ متن شما در صفحه مانده است، دوباره ارسال کنید.")
        }
    }

    /// کالاهایی که کاربر همین متن را برای کالای دیگری هم نوشته (§30).
    /// خطای شبکه / سرور قدیمی = خالی: ارسال دیدگاه هیچ‌وقت به‌خاطر این هشدار متوقف نمی‌شود.
    func findDuplicateTexts(_ items: [(Int, String)], orderForm: Bool) async -> Set<Int> {
        let body = ReviewTextCheckRequest(items: items.map { .init(productId: $0.0, content: $0.1) }, orderForm: orderForm ? 1 : 0)
        return await withTaskGroup(of: Set<Int>.self) { group in
            group.addTask {
                guard let r = try? await ApiService.checkReviewText(body), r.isSuccessful else { return [] }
                return Set((r.body?.items ?? []).filter { $0.warning == "duplicate" }.map { $0.productId })
            }
            // سقف انتظار ۸ ثانیه
            group.addTask {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                return []
            }
            let first = await group.next() ?? []
            group.cancelAll()
            return first
        }
    }

    /// ریز واریز و برداشت صندوق (صفحه‌بندی ۲۰تایی)
    func getBox(page: Int = 1) async -> ApiResult<RewardBoxLedgerResponse> {
        do {
            let r = try await ApiService.getRewardBox(page: page)
            if r.isSuccessful, let body = r.body { return .success(body) }
            return .error("دریافت صندوق پاداش با خطا مواجه شد.")
        } catch {
            return .error("خطا در اتصال به اینترنت.")
        }
    }

    /// مبالغ هر بخش فرم دیدگاه این کالا (nil = سرور قدیمی / خطا: فرم بدون پاداش)
    func getProductReward(_ slug: String) async -> ProductReviewRewardDto? {
        do {
            let r = try await ApiService.getProductReviewReward(slug)
            return r.isSuccessful ? r.body : nil
        } catch {
            return nil
        }
    }
}
