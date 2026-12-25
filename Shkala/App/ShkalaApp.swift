import SwiftUI

@main
struct ShkalaApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // معادل ShkalaApplication.onCreate اندروید: گزارش خطا (هندلر کرش) و اعلان‌ها
        ErrorReporter.initialize()
        PushNotifier.setup()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // لینک بیرونی (shkala://open یا لینک سایت با Universal Link): تا بالا اومدن صفحه‌ی اصلی نگه داشته می‌شه
                .onOpenURL { url in DeepLinkCenter.shared.pending = url }
        }
        // برگشتن اپ به جلو: بررسی اعلان‌های جدید (معادل onResume اکتیویتی اندروید)
        .onChange(of: scenePhase) { phase in
            if phase == .active && !ScreenshotMode.isActive { PushSync.checkNow() }
            // رفتن اپ به پس‌زمینه: زمان‌بندی بررسی بعدی اعلان‌ها (بعد از ثبت هندلر توسط SwiftUI)
            if phase == .background && !ScreenshotMode.isActive { PushSync.scheduleBackgroundRefresh() }
        }
        // بررسی دوره‌ای اعلان‌ها در پس‌زمینه (معادل PushJobService اندروید؛ زمان اجرا دست iOS است)
        .backgroundTask(.appRefresh(PushSync.BACKGROUND_TASK_ID)) {
            PushSync.scheduleBackgroundRefresh()
            _ = await PushSync.shared.sync()
        }
    }
}

/// معادل MainActivity اپ اندروید: اسپلش ← اینترو (فقط بار اول) ← صفحه‌ی اصلی اپ
struct RootView: View {
    private enum AppStage { case splash, intro, main }

    @StateObject private var themePreference = ThemePreferenceManager()
    @State private var startupViewModel = StartupViewModel()
    @State private var stage: AppStage = .splash
    /// هر بار «تلاش مجدد» = بارگذاری مجدد کامل اپ از اسپلش (مثل recreate() اندروید)
    @State private var launchId = UUID()
    /// هشدار VPN موقع بالا اومدن اپ (معادل showStartupVpnWarning اندروید)
    @State private var showStartupVpnWarning = false

    private let screenshot = ScreenshotMode.current

    var body: some View {
        content
            .id(launchId)
            .shkalaTheme(darkTheme: screenshot?.dark ?? themePreference.isDarkTheme)
    }

    @ViewBuilder
    private var content: some View {
        if let screenshot {
            screenshotContent(screenshot)
        } else {
            switch stage {
            case .splash:
                SplashStage(viewModel: startupViewModel, onRetry: restart) {
                    showStartupVpnWarning = isVpnActive()
                    // آمار نصب، اعلان‌های جدید و صف گزارش خطا (یک‌بار در هر اجرا، در پس‌زمینه)
                    AppTelemetry.onStartupCompleted()
                    stage = IntroPreferenceManager.hasSeenIntro() ? .main : .intro
                }
            case .intro:
                IntroScreen(onFinish: {
                    IntroPreferenceManager.markIntroAsSeen()
                    stage = .main
                })
                .systemBarsBackground()
            case .main:
                // معادل MaintenanceGate { AppRoot } + لایه‌ی همیشگی گفتینو
                ZStack {
                    MaintenanceGate {
                        ZStack {
                            AppRoot(
                                isDarkTheme: themePreference.isDarkTheme,
                                onToggleTheme: { themePreference.setDarkTheme(!themePreference.isDarkTheme) }
                            )
                            // دیالوگ‌های شروع به‌ترتیب: هشدار VPN ← ...
                            StartupDialogsHost(
                                showVpnWarning: showStartupVpnWarning,
                                onVpnWarningDismiss: { showStartupVpnWarning = false }
                            )
                        }
                    }
                    GoftinoChatOverlay()
                }
                .systemBarsBackground()
            }
        }
    }

    private func restart() {
        startupViewModel = StartupViewModel()
        stage = .splash
        launchId = UUID()
    }

    @ViewBuilder
    private func screenshotContent(_ mode: ScreenshotMode) -> some View {
        switch mode.screen {
        case .splash(let ms):
            AppSplashScreen(progress: 60, fixedTimeMs: ms).systemBarsBackground()
        case .splashOffline:
            AppSplashScreen(offlineMessage: StartupViewModel.MESSAGE_NO_INTERNET, fixedTimeMs: SPLASH_LOGO_MOTION_MS)
                .systemBarsBackground()
        case .intro(let page):
            IntroScreen(onFinish: {}, initialPage: page).systemBarsBackground()
        case .main:
            // صفحه‌ی اصلی با داده‌ی زنده‌ی سایت (شبیه‌ساز CI به shkala.com دسترسی داره)
            AppRoot(isDarkTheme: mode.dark).systemBarsBackground()
        case .drawer:
            AppRoot(isDarkTheme: mode.dark, initialDrawerOpen: true).systemBarsBackground()
        case .auth(let state):
            AuthScreen(onLoginSuccess: {}, viewModel: ScreenshotMode.authViewModel(state)).systemBarsBackground()
        case .product(let slug):
            AppRoot(isDarkTheme: mode.dark)
                .systemBarsBackground()
                .task { await ScreenshotMode.openProduct(slug) }
        case .cart:
            AppRoot(isDarkTheme: mode.dark, initialCartOpen: true).systemBarsBackground()
        case .suggestions(let panel):
            // «محصولات پیشنهادی» با داده‌ی نمونه (endpoint تا دیپلوی سرور روی سایت زنده نیست)
            ScreenshotSuggestionsHost(panel: panel).systemBarsBackground()
        case .suggestionsPage:
            ScreenshotSuggestionsHost(panel: false, page: true).systemBarsBackground()
        case .order(let part):
            ScreenshotOrderHost(mode: part).systemBarsBackground()
        case .orderReview(let part):
            ScreenshotOrderReviewHost(mode: part).systemBarsBackground()
        case .popup(let mode):
            ScreenshotPopupHost(mode: mode).systemBarsBackground()
        case .filters:
            ScreenshotFiltersHost().systemBarsBackground()
        case .route(let name):
            AppRoot(isDarkTheme: mode.dark)
                .systemBarsBackground()
                .overlay { ScreenshotUpdateDialogHost() }
                .task { ScreenshotMode.openRoute(name) }
        case .maintenance(let countdown):
            MaintenanceScreen(
                title: nil,
                description: "برای ارائه‌ی تجربه‌ای بهتر، فروشگاه سیما حفاظ خزر در حال بروزرسانی است و به‌زودی با امکانات تازه برمی‌گردیم. از شکیبایی شما سپاسگزاریم.",
                contacts: AppContactsDto(
                    mobile1: "09120398602", mobile2: "09115585589", landline: "01333234659",
                    whatsappUrl: "http://wa.me/+989120398602", baleUrl: "https://web.bale.ai/chat?uid=1061321461"
                ),
                endsAtMillis: countdown ? nowMs() + ((2 * 3600 + 15 * 60 + 42) * 1000) : nil
            )
            .systemBarsBackground()
        }
    }
}

/// اسپلش + اجرای بارگذاری واقعی (معادل LaunchedEffect های MainActivity اندروید)
private struct SplashStage: View {
    @ObservedObject var viewModel: StartupViewModel
    @ObservedObject private var network = NetworkMonitor.shared
    let onRetry: () -> Void
    let onFinished: () -> Void

    var body: some View {
        AppSplashScreen(progress: viewModel.progress, offlineMessage: viewModel.offlineMessage, onRetry: onRetry)
            .systemBarsBackground()
            .task {
                let startup = await viewModel.startIfNeeded()
                // حداقل زمان نمایش اسپلش = طول لوگوموشن (بارگذاری هم‌زمان در جریانه)
                try? await Task.sleep(nanoseconds: UInt64(SPLASH_LOGO_MOTION_MS * 1_000_000))
                await startup.value
                if await !network.isInternetAvailable { await viewModel.markOffline() }
                // اینترنت قطع بود / قطع شد: روی اسپلش با پیام «عدم دسترسی» و دکمه‌ی تلاش مجدد می‌مونیم
                if await viewModel.offlineMessage != nil { return }
                // فرصت برای اینکه انیمیشن نوار به ۱۰۰٪ برسه و دیده بشه
                try? await Task.sleep(nanoseconds: 450_000_000)
                await MainActor.run { onFinished() }
            }
            // قطع شدن اینترنت در حین بارگذاری: ۲ ثانیه صبر و دوباره بررسی
            .onChange(of: network.isInternetAvailable) { available in
                if !available && viewModel.offlineMessage == nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        if !network.isInternetAvailable { viewModel.markOffline() }
                    }
                } else if available && viewModel.offlineMessage != nil {
                    // وصل شدن دوباره‌ی اینترنت: اپ خودکار از نو بارگذاری می‌شه
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        if network.isInternetAvailable { onRetry() }
                    }
                }
            }
    }
}

/// حالت عکس‌برداری خودکار در CI: با آرگومان اجرای «-shkScreen <نام>» یک صفحه‌ی ثابت نمایش داده می‌شه.
/// نمونه‌ها: splash:1200 ، splash:3750 ، splash-offline ، intro:0 ، intro:5 ، main ، auth:code ، maintenance ،
/// maintenance-countdown ، drawer  (و «-shkDark» برای تم تاریک، «-shkScrollY 1200» برای اسکرول صفحه‌ی اصلی)
struct ScreenshotMode {
    enum Screen {
        case splash(Double)
        case splashOffline
        case intro(Int)
        case main
        case drawer
        case auth(String)
        case maintenance(Bool)
        // مرحله‌ی ۴: صفحه‌ی محصول (اسلاگ خالی = پربازدیدترین محصول موجود) و شیت سبد خرید
        case product(String)
        case cart
        // «محصولات پیشنهادی» (suggestions / suggestions:panel / suggestions:page = دکمه‌ها + شیت دکمه با سبد نمونه)
        case suggestions(Bool)
        case suggestionsPage
        // جزئیات سفارش و فاکتور PDF با داده‌ی نمونه (order:detail / order:invoice) و سایدبار فیلتر چندانتخابی (filters)
        case order(String)
        case filters
        // فرم بومی دیدگاه سفارش با داده‌ی نمونه (order-review:multi / single / burst / rain / ask / thanks / expired / off)
        case orderReview(String)
        // پاپ‌آپ با داده‌ی نمونه (popup:v-image / v-split / h-image / h-top / h-wide / h-side / legacy)
        case popup(String)
        // صفحه‌های تسویه‌حساب/پرداخت/سفارش‌ها که بدون ورود هم باز می‌شن (route:<نام>)
        case route(String)
    }

    /// فقط عکس‌برداری: باز کردن یک صفحه‌ی ثابت روی پشته‌ی ناوبری
    @MainActor
    static func openRoute(_ name: String) {
        let nav = AppNavigator.shared
        switch name {
        case "order-success": nav.navigate(.orderResult(kind: .SUCCESS, uuid: "8f3a21c7"))
        case "order-review": nav.navigate(.orderResult(kind: .PENDING_REVIEW, uuid: "8f3a21c7"))
        case "order-coordination": nav.navigate(.orderResult(kind: .PENDING_COORDINATION, uuid: "8f3a21c7"))
        case "order-failed": nav.navigate(.orderResult(kind: .FAILED, uuid: nil))
        case "address-form": nav.navigate(.addressForm(id: nil))
        case "map": nav.navigate(.mapPicker)
        case "orders": nav.navigate(.ordersList)
        case "checkout": nav.navigate(.checkout)
        // مرحله‌ی ۵ - بخش ۱: تب دسته‌بندی‌ها (سه تب)، فهرست‌ها، جستجو، برند و مجله
        case "categories": nav.selectTab(.CATEGORIES)
        case "categories-brands":
            PendingCategoriesTabViewModel.shared.requestedTab = 1
            nav.selectTab(.CATEGORIES)
        case "categories-articles":
            PendingCategoriesTabViewModel.shared.requestedTab = 2
            nav.selectTab(.CATEGORIES)
        case "discount": nav.navigate(.categoryProducts(slug: AppRoute.DISCOUNT_PRODUCTS_SLUG, title: "پیشنهاد شگفت‌انگیز"))
        case "latest": nav.navigate(.categoryProducts(slug: AppRoute.LATEST_PRODUCTS_SLUG, title: "جدیدترین محصولات"))
        case "search": nav.navigate(.searchResults(query: "دوربین", categorySlug: nil))
        case "magazine": nav.navigate(.magazine)
        // اولین دسته‌ی دارای زیردسته (برای دیدن کاروسل زیردسته‌ها)
        case "category-first", "category-list":
            Task {
                if case .success(let cats) = await CatalogRepository().getCategories(),
                   let c = cats.first(where: { !($0.childs ?? []).isEmpty }) ?? cats.first {
                    nav.navigate(.categoryProducts(slug: c.slug, title: c.title))
                }
            }
        // اولین برندِ دارای محصول
        case "brand-first":
            Task {
                if case .success(let brands) = await ContentRepository().getBrandsList(),
                   let b = brands.first(where: { $0.productsCount > 0 }) ?? brands.first {
                    nav.navigate(.brand(slug: b.slug))
                }
            }
        // مرحله‌ی ۵ - بخش ۴ تا ۷: ابزارها، پرسش‌ها، قوانین، تماس، مقاله‌ها، مقایسه، اطلاعیه و ...
        case "tools": nav.navigate(.tools)
        case "hdd": nav.navigate(.hddCalculator)
        case "faq": nav.navigate(.faqList)
        case "terms": nav.navigate(.terms)
        case "contact": nav.navigate(.contactUs)
        case "articles": nav.navigate(.articleList(slug: ALL_ARTICLES_SLUG, title: "مجله"))
        case "compare": nav.navigate(.compare)
        case "in-carts": nav.navigate(.inCartsNow)
        case "announcement": nav.navigate(.announcement)
        // مرحله‌ی ۶: مودال بروزرسانی (عادی / اجباری) با داده‌ی نمونه
        case "update": AppUpdateViewModel.shared.showScreenshotPreview(forced: false)
        case "update-forced": AppUpdateViewModel.shared.showScreenshotPreview(forced: true)
        case "guaranty": nav.navigate(.webpage(url: ApiConstants.BASE_URL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/guaranty/"))
        // اولین مقاله‌ی مجله (صفحه‌ی مقاله + دیدگاه‌ها)
        case "article-first":
            Task {
                let repo = ContentRepository()
                if case .success(let page) = await repo.getArticles(),
                   let a = page.items.first,
                   case .success(let detail) = await repo.getArticleDetail(a.slug) {
                    nav.navigate(.articleDetail(slug: a.slug, title: detail.title, html: detail.content ?? "", imageUrl: a.image?.url))
                }
            }
        default: break
        }
    }

    static var isActive: Bool { current != nil }

    /// وضعیت‌های نمایشی صفحه‌ی ورود: phone / phone-error / password / code / code-error / code-success
    @MainActor
    static func authViewModel(_ name: String) -> AuthViewModel {
        let vm = AuthViewModel()
        var s = AuthUiState()
        switch name {
        case "phone-error":
            s.phone = "0912"
            s.errorMessage = "شماره موبایل معتبر نیست. مثال: 09123456789"
        case "password":
            s.loginMode = .PASSWORD
            s.phone = "09123456789"
            s.password = "secret12"
        case "code":
            s.step = .ENTER_CODE
            s.phone = "09123456789"
            s.code = "48"
            s.remainingSeconds = 97
        case "code-error":
            s.step = .ENTER_CODE
            s.phone = "09123456789"
            s.code = "48213"
            s.remainingSeconds = 0
            s.otpStatus = .error
            s.errorMessage = "کد تایید اشتباه است."
        case "code-success":
            s.step = .ENTER_CODE
            s.phone = "09123456789"
            s.code = "48213"
            s.remainingSeconds = 45
            s.otpStatus = .success
        default:
            break
        }
        vm.debugSetState(s)
        return vm
    }

    /// فقط عکس‌برداری: باز کردن صفحه‌ی یک محصول؛ بدون اسلاگ، پربازدیدترین محصول موجود از سرور گرفته می‌شه
    @MainActor
    static func openProduct(_ slug: String) async {
        var target = slug
        if target.isEmpty {
            var filter = ProductSortFilter()
            filter.sort = .MOST_VIEWED
            filter.onlyAvailable = true
            if case .success(let page) = await CatalogRepository().getProducts(sortFilter: filter),
               let first = page.items.first {
                target = first.slug
            }
        }
        guard !target.isEmpty else { return }
        AppNavigator.shared.navigate(.productDetail(slug: target))
    }

    /**
     * فقط عکس‌برداری CI («-shkSampleInstallments»): تا وقتی سرور کلید installment_gateways رو نفرسته
     * (قبل از دیپلوی سایت)، کارت‌های قسطی با همین نمونه (همون شکل خروجی سرور) نمایش داده می‌شن.
     * در اپ واقعی همیشه nil است.
     */
    static let sampleInstallmentGateways: [InstallmentGatewayDto]? = {
        guard current != nil, ProcessInfo.processInfo.arguments.contains("-shkSampleInstallments") else { return nil }
        let json = """
        [{"id":"snapppay","name":"اسنپ‌پی","title":"هر قسط با اسنپ‌پی:","description":"4 قسط ماهانه، بدون سود، چک و ضامن.","icon":"/img/gateways/snapppay.png","installments":4,"max_amount":null},
         {"id":"torobpay","name":"ترب‌پی","title":"هر قسط با ترب‌پی:","description":"4 قسط ماهانه، بدون سود، چک و ضامن.","icon":"/img/gateways/torobpay.png","installments":4,"max_amount":null},
         {"id":"digipay","name":"دیجی‌پی","title":"هر قسط با دیجی‌پی:","description":"4 قسط ماهانه، بدون سود، چک و ضامن.","icon":"/img/gateways/digipay.png","installments":4,"max_amount":null}]
        """
        return try? JSONDecoder().decode([InstallmentGatewayDto].self, from: Data(json.utf8))
    }()

    let screen: Screen
    let dark: Bool
    /// «-shkScrollY <عدد>»: اسکرول صفحه‌ی اصلی به این موقعیت (pt) برای عکس از بخش‌های پایین
    var scrollY: CGFloat = 0

    static let current: ScreenshotMode? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-shkScreen"), i + 1 < args.count else { return nil }
        let value = args[i + 1]
        let dark = args.contains("-shkDark")
        let parts = value.split(separator: ":").map(String.init)
        let screen: Screen
        switch parts.first {
        case "splash": screen = .splash(Double(parts.count > 1 ? parts[1] : "") ?? SPLASH_LOGO_MOTION_MS)
        case "splash-offline": screen = .splashOffline
        case "intro": screen = .intro(Int(parts.count > 1 ? parts[1] : "") ?? 0)
        case "auth": screen = .auth(parts.count > 1 ? parts[1] : "phone")
        case "drawer": screen = .drawer
        case "maintenance": screen = .maintenance(false)
        case "maintenance-countdown": screen = .maintenance(true)
        case "product": screen = .product(parts.count > 1 ? parts[1...].joined(separator: ":") : "")
        case "cart": screen = .cart
        case "suggestions": screen = parts.count > 1 && parts[1] == "page" ? .suggestionsPage : .suggestions(parts.count > 1 && parts[1] == "panel")
        case "order": screen = .order(parts.count > 1 ? parts[1] : "detail")
        case "filters": screen = .filters
        case "order-review": screen = .orderReview(parts.count > 1 ? parts[1] : "multi")
        case "popup": screen = .popup(parts.count > 1 ? parts[1] : "h-top")
        case "route": screen = .route(parts.count > 1 ? parts[1] : "")
        default: screen = .main
        }
        var scrollY: CGFloat = 0
        if let j = args.firstIndex(of: "-shkScrollY"), j + 1 < args.count, let v = Double(args[j + 1]) { scrollY = CGFloat(v) }
        return ScreenshotMode(screen: screen, dark: dark, scrollY: scrollY)
    }()
}

/// فقط عکس‌برداری CI: پیدا کردن UIScrollView والد و اسکرول به موقعیت y (بعد از بارگذاری داده‌ها)
struct ScreenshotScrollOffset: UIViewRepresentable {
    let y: CGFloat

    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: .zero)
        v.isUserInteractionEnabled = false
        guard y > 0 else { return v }
        // چند بار تلاش، چون محتوای صفحه بعد از رسیدن داده‌های سرور بلند می‌شه
        for delay in [2.5, 4.0, 5.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak v] in
                var s = v?.superview
                while s != nil && !(s is UIScrollView) { s = s?.superview }
                guard let scroll = s as? UIScrollView else { return }
                let maxY = max(0, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
                scroll.setContentOffset(CGPoint(x: 0, y: min(y, maxY) - scroll.adjustedContentInset.top), animated: false)
            }
        }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// فقط عکس‌برداری: مودال بروزرسانی (در اپ واقعی داخل StartupDialogsHost رندر می‌شه)
private struct ScreenshotUpdateDialogHost: View {
    @ObservedObject private var viewModel = AppUpdateViewModel.shared
    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .siteDialog(isPresented: $viewModel.showDialog, dismissOnClickOutside: false) {
                AppUpdateDialog(viewModel: viewModel)
            }
    }
}

/// فقط عکس‌برداری: شیت «محصولات پیشنهادی» با داده‌ی نمونه
private struct ScreenshotSuggestionsHost: View {
    let panel: Bool
    var page = false
    @Environment(\.shkColors) private var colors

    // سبد نمونه: پیشنهاد ۱۱ با ۲ عدد (−) و پیشنهاد ۱۲ با حداقل سفارش ۲ (سطل زباله)
    private static let cartFixture = """
    {"status":"ok","total_price":0,"total_discount":0,"total_final_price":0,"items":[
     {"id":501,"consignment_id":1,"inventory_id":101,"count":2,"price":2190000,"discount":0,"product":{"id":11,"title":"دوربین","slug":"cam-11","image":null}},
     {"id":502,"consignment_id":1,"inventory_id":121,"count":2,"price":890000,"discount":0,"product":{"id":12,"title":"سیم","slug":"wire-12","image":null}}
    ]}
    """

    private static let buttonsFixture = """
    [{"title":"پیشنهاد ما برای تکمیل خریدتان","style":1,"count":5,"images":[{"image":null,"title":"a"},{"image":null,"title":"b"},{"image":null,"title":"c"}]},
     {"title":"پیشنهاد ما برای تکمیل خریدتان","style":4,"count":2,"images":[{"image":null,"title":"a"},{"image":null,"title":"b"}]},
     {"title":"لوازم جانبی پیشنهادی","style":4,"count":6,"images":[{"image":null,"title":"a"},{"image":null,"title":"b"},{"image":null,"title":"c"}]}]
    """

    private static let fixture = """
    {"status":"ok","items":[
     {"id":11,"uuid":"p-1011","title":"دوربین مداربسته بولت ۴ مگاپیکسل دید در شب","slug":"cam-11","image":null,"prop_names":[],"default_inventory_id":101,
      "variants":[{"inventory_id":101,"props":[],"price":2450000,"final_price":2190000,"discount_percent":11,"is_partner_price":false,"stock":12,"min":1,"max":4,"in_stock":true}]},
     {"id":12,"uuid":"p-1012","title":"سیم خاردار حلقوی گالوانیزه","slug":"wire-12","image":null,"prop_names":["رنگ"],"default_inventory_id":121,
      "variants":[{"inventory_id":121,"props":[{"name":"رنگ","type":"color","value":"نقره‌ای","color":"#c0c0c0","image":null}],"price":890000,"final_price":890000,"discount_percent":null,"is_partner_price":false,"stock":30,"min":2,"max":10,"in_stock":true},
                  {"inventory_id":122,"props":[{"name":"رنگ","type":"color","value":"سبز","color":"#1e8f4e","image":null}],"price":940000,"final_price":940000,"discount_percent":null,"is_partner_price":false,"stock":4,"min":1,"max":4,"in_stock":true},
                  {"inventory_id":123,"props":[{"name":"رنگ","type":"color","value":"مشکی","color":"#222222","image":null}],"price":940000,"final_price":940000,"discount_percent":null,"is_partner_price":false,"stock":0,"min":1,"max":0,"in_stock":false}]},
     {"id":13,"uuid":"p-1013","title":"تیرک فلزی نصب حفاظ","slug":"post-13","image":null,"prop_names":["رنگ","ارتفاع"],"default_inventory_id":131,
      "variants":[{"inventory_id":131,"props":[{"name":"رنگ","type":"color","value":"سبز","color":"#1e8f4e","image":null},{"name":"ارتفاع","type":"text","value":"2 متر","color":null,"image":null}],"price":350000,"final_price":315000,"discount_percent":10,"is_partner_price":false,"stock":40,"min":1,"max":20,"in_stock":true},
                  {"inventory_id":132,"props":[{"name":"رنگ","type":"color","value":"سبز","color":"#1e8f4e","image":null},{"name":"ارتفاع","type":"text","value":"1.5 متر","color":null,"image":null}],"price":250000,"final_price":250000,"discount_percent":null,"is_partner_price":false,"stock":0,"min":1,"max":0,"in_stock":false},
                  {"inventory_id":133,"props":[{"name":"رنگ","type":"color","value":"مشکی","color":"#222222","image":null},{"name":"ارتفاع","type":"text","value":"2.5 متر","color":null,"image":null}],"price":420000,"final_price":420000,"discount_percent":null,"is_partner_price":false,"stock":3,"min":1,"max":3,"in_stock":true}]}
    ]}
    """

    private var items: [ProductSuggestionDto] {
        (try? JSONDecoder().decode(ProductSuggestionsResponse.self, from: Data(Self.fixture.utf8)))?.items ?? []
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if page {
                colors.background.ignoresSafeArea()
                VStack(spacing: 10) {
                    ForEach(Array(((try? JSONDecoder().decode([SuggestionButtonDto].self, from: Data(Self.buttonsFixture.utf8))) ?? []).enumerated()), id: \.offset) { _, b in
                        ProductSuggestionsButton(data: b, mainImage: nil, onClick: {})
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 60)
            }
            Color.black.opacity(0.4).ignoresSafeArea()
            ProductSuggestionsSheet(
                suggestions: items, onDismiss: {}, onOpenProduct: { _ in }, onOpenCart: {},
                pageTitle: page ? "پیشنهاد ما برای تکمیل خریدتان" : nil,
                initialPanelItemId: panel ? 13 : nil
            )
            .task {
                if let cart = try? JSONDecoder().decode(CartResponse.self, from: Data(Self.cartFixture.utf8)) {
                    CartViewModel.shared.setScreenshotItems(cart.items)
                }
            }
                .frame(height: 640, alignment: .top)
                .background(colors.background)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .ignoresSafeArea(edges: .bottom)
    }
}
