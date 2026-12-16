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
