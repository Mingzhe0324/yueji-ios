import Foundation
import UserNotifications

// MARK: - Malaysian tax relief

/// A spending-based personal relief the person tracks for one year of assessment (YA = the calendar year
/// the money was spent). Status reliefs (individual, spouse, children, disability) are automatic on Form BE
/// and are not tracked here.
struct TaxReliefClaim: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var year: Int
    /// A `TaxRelief.Category` id.
    var category: String
    var cents: Int
    var date: Date
    var title: String
    /// The ledger entry this claim comes from; nil for payments outside YueJi (EPF, payroll insurance).
    var expenseID: String? = nil
    var note: String = ""
    func validate() throws {
        guard !id.isEmpty, id.count <= 100, (2000...2100).contains(year), TaxRelief.category(category) != nil,
              cents > 0, cents <= 10_000_000_000,
              date.timeIntervalSince1970.isFinite, date.timeIntervalSince1970 >= 0, date.timeIntervalSince1970 < 4_102_444_800,
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.count <= 200,
              note.count <= 1000, (expenseID?.count ?? 0) <= 200, expenseID.map({ !$0.isEmpty }) ?? true else {
            throw reviewError("请检查扣税项目、金额和日期。", "Check the relief item, amount and date.", "Semak item pelepasan, amaun dan tarikh.")
        }
    }
}

enum TaxRelief {
    struct Category: Identifiable, Equatable {
        let id: String
        /// A sub-limit sits inside its parent's limit, for example dental inside medical.
        let parent: String?
        let symbol: String
        /// Ringgit cents by year of assessment; a year missing here means the relief did not exist.
        let limits: [Int: Int]
        /// Words that are enough on their own to suggest a ledger entry. Latin words match whole words;
        /// Chinese words match anywhere.
        let keywords: [String]
        /// Words too broad on their own, such as "universiti", which is also a street and area name.
        /// They count only together with one of `needs`.
        var weakKeywords: [String] = []
        var needs: [String] = []
        /// Words that rule the category out, such as "motor" for an insurance payment.
        var excludes: [String] = []
        /// Whether a transport payment (petrol, toll, Grab) can belong here. Only EV charging can.
        var allowsTransport = false
        var name: String { TaxRelief.name(id) }
        var theme: Theme { TaxRelief.theme(of: parent ?? id) }
        var detail: String { TaxRelief.detail(id) }
    }
    /// The years whose limits come from published YA2025/YA2026 relief lists. Later years reuse YA2026
    /// until LHDN publishes changes; earlier years reuse YA2025. Every limit can be changed per year.
    static let knownYears = 2025...2026
    static let categories: [Category] = {
        func both(_ ringgit: Int) -> [Int: Int] { [2025: ringgit * 100, 2026: ringgit * 100] }
        return [
            Category(id: "lifestyle", parent: nil, symbol: "book.fill", limits: both(2_500),
                     keywords: ["popular bookstore", "mph", "kinokuniya", "bookxcess", "big bad wolf", "unifi", "time internet", "maxis fibre", "celcomdigi fibre", "yes 5g", "apple store", "machines", "书店", "买书", "电脑", "宽频"]),
            Category(id: "sports", parent: nil, symbol: "figure.run", limits: both(1_000),
                     keywords: ["decathlon", "gym", "fitness", "anytime fitness", "fitness first", "celebrity fitness", "jetts", "badminton", "futsal", "swimming", "court booking", "yoga", "marathon", "健身", "羽毛球", "游泳", "球场"]),
            Category(id: "medical", parent: nil, symbol: "cross.case.fill", limits: both(10_000), keywords: []),
            Category(id: "medical.vaccination", parent: "medical", symbol: "syringe.fill", limits: both(1_000), keywords: ["vaccine", "vaccination", "vaksin", "suntikan", "疫苗"]),
            Category(id: "medical.dental", parent: "medical", symbol: "mouth.fill", limits: both(1_000), keywords: ["dental", "dentist", "pergigian", "orthodontic", "牙医", "牙科", "洗牙", "牙套"]),
            Category(id: "medical.checkup", parent: "medical", symbol: "stethoscope", limits: both(1_000),
                     keywords: ["health screening", "medical check", "bp healthcare", "pathlab", "lablink", "mental health", "counselling", "体检", "验血"]),
            Category(id: "medical.learning", parent: "medical", symbol: "brain.head.profile", limits: [2025: 600_000, 2026: 1_000_000], keywords: ["early intervention", "therapy centre"]),
            Category(id: "parentsMedical", parent: nil, symbol: "figure.2.and.child.holdinghands", limits: both(8_000), keywords: ["nursing home", "caregiver"]),
            Category(id: "parentsMedical.checkup", parent: "parentsMedical", symbol: "heart.text.square.fill", limits: both(1_000), keywords: []),
            Category(id: "educationSelf", parent: nil, symbol: "graduationcap.fill", limits: both(7_000), keywords: ["yuran pengajian", "yuran semester", "tuition fee", "course fee", "semester fee", "bendahari", "bursary", "学费"],
                     weakKeywords: ["universiti", "university", "kolej", "college", "politeknik", "institut", "institute", "um", "ukm", "upm", "usm", "utm", "uitm", "大学"],
                     needs: ["fee", "fees", "yuran", "bayaran", "semester", "registration", "pendaftaran", "tuition", "exam", "peperiksaan", "course", "kursus", "学费", "注册"]),
            Category(id: "educationSelf.upskilling", parent: "educationSelf", symbol: "hammer.fill", limits: both(2_000), keywords: ["hrd corp", "upskilling", "进修"]),
            Category(id: "childcare", parent: nil, symbol: "figure.and.child.holdinghands", limits: both(3_000), keywords: ["taska", "tadika", "kindergarten", "childcare", "daycare", "transit centre", "托儿所", "幼儿园"]),
            Category(id: "breastfeeding", parent: nil, symbol: "drop.fill", limits: both(1_000), keywords: ["breast pump", "breastfeeding"]),
            Category(id: "sspn", parent: nil, symbol: "building.columns.fill", limits: both(8_000), keywords: ["sspn", "ptptn"]),
            Category(id: "epf", parent: nil, symbol: "lock.shield.fill", limits: both(4_000), keywords: ["kwsp", "epf", "公积金"]),
            Category(id: "lifeInsurance", parent: nil, symbol: "shield.lefthalf.filled", limits: both(3_000), keywords: ["life insurance", "family takaful", "人寿保险"],
                     excludes: TaxRelief.nonPersonalInsurance),
            Category(id: "educationMedicalInsurance", parent: nil, symbol: "cross.vial.fill", limits: both(4_000),
                     keywords: ["prudential", "great eastern", "aia", "allianz", "etiqa", "takaful", "zurich", "tokio marine", "manulife", "medical card", "医药卡", "医疗保险"],
                     excludes: TaxRelief.nonPersonalInsurance),
            Category(id: "prs", parent: nil, symbol: "chart.line.uptrend.xyaxis", limits: both(3_000), keywords: ["private retirement", "prs", "私人退休"]),
            Category(id: "socso", parent: nil, symbol: "person.badge.shield.checkmark.fill", limits: both(350), keywords: ["perkeso", "socso"]),
            Category(id: "greenHome", parent: nil, symbol: "bolt.car.fill", limits: both(2_500),
                     keywords: ["chargev", "gentari", "jomcharge", "dc handal", "shell recharge", "tnb electron", "ev charging", "composter", "充电桩"], allowsTransport: true),
            Category(id: "tourism", parent: nil, symbol: "ticket.fill", limits: [2026: 100_000],
                     keywords: ["zoo negara", "aquaria", "museum", "muzium", "sunway lagoon", "legoland", "skyworlds", "taman negara", "national park", "theme park", "geopark", "动物园", "博物馆", "主题公园"]),
            Category(id: "disabilityEquipment", parent: nil, symbol: "figure.roll", limits: both(6_000), keywords: ["wheelchair", "hearing aid"]),
            Category(id: "firstHomeLoan", parent: nil, symbol: "house.fill", limits: both(7_000), keywords: []),
        ]
    }()
    /// Car, travel and home cover are not personal life or medical insurance.
    static let nonPersonalInsurance = ["motor", "car", "kereta", "kenderaan", "vehicle", "travel", "perjalanan", "home", "rumah", "fire", "kebakaran", "车险", "旅游保险"]

    /// Groups the reliefs on screen and in the relief picker.
    enum Theme: Int, CaseIterable, Identifiable {
        case health, education, lifestyle, savings
        var id: Int { rawValue }
        var label: String {
            switch self {
            case .health: return tr("医疗与健康", "Health", "Kesihatan")
            case .education: return tr("教育与子女", "Education & children", "Pendidikan & anak")
            case .lifestyle: return tr("生活与运动", "Lifestyle & sports", "Gaya hidup & sukan")
            case .savings: return tr("保险、储蓄与房屋", "Insurance, savings & home", "Insurans, simpanan & rumah")
            }
        }
    }
    static func theme(of id: String) -> Theme {
        switch id {
        case "medical", "parentsMedical", "disabilityEquipment", "breastfeeding": return .health
        case "educationSelf", "childcare", "sspn": return .education
        case "lifestyle", "sports", "tourism", "greenHome": return .lifestyle
        default: return .savings
        }
    }

    static func category(_ id: String) -> Category? { categories.first { $0.id == id } }
    static var topLevel: [Category] { categories.filter { $0.parent == nil } }
    static func children(of id: String) -> [Category] { categories.filter { $0.parent == id } }
    /// The published default for a year; nil when the relief is not available that year.
    static func defaultLimit(_ id: String, year: Int) -> Int? {
        guard let category = category(id) else { return nil }
        if let value = category.limits[year] { return value }
        if year > knownYears.upperBound { return category.limits[knownYears.upperBound] }
        if year < knownYears.lowerBound { return category.limits[knownYears.lowerBound] }
        return nil
    }
    static func limitKey(_ id: String, year: Int) -> String { "\(year)|\(id)" }

    static func name(_ id: String) -> String {
        switch id {
        case "lifestyle": return tr("生活方式", "Lifestyle", "Gaya hidup")
        case "sports": return tr("运动（额外）", "Sports (additional)", "Sukan (tambahan)")
        case "medical": return tr("医疗费用", "Medical expenses", "Perbelanjaan perubatan")
        case "medical.vaccination": return tr("疫苗", "Vaccination", "Vaksinasi")
        case "medical.dental": return tr("牙科", "Dental treatment", "Rawatan pergigian")
        case "medical.checkup": return tr("体检与心理健康", "Check-ups & mental health", "Pemeriksaan & kesihatan mental")
        case "medical.learning": return tr("儿童学习障碍", "Child learning disability", "Masalah pembelajaran anak")
        case "parentsMedical": return tr("父母医疗与护理", "Parents' medical & care", "Perubatan & penjagaan ibu bapa")
        case "parentsMedical.checkup": return tr("父母体检", "Parents' check-ups", "Pemeriksaan ibu bapa")
        case "educationSelf": return tr("本人教育费", "Education fees (self)", "Yuran pendidikan (sendiri)")
        case "educationSelf.upskilling": return tr("技能提升课程", "Upskilling courses", "Kursus peningkatan kemahiran")
        case "childcare": return tr("托儿所与幼儿园", "Childcare & kindergarten", "Taska & tadika")
        case "breastfeeding": return tr("哺乳用品", "Breastfeeding equipment", "Peralatan penyusuan")
        case "sspn": return tr("SSPN 净储蓄", "SSPN net savings", "Simpanan bersih SSPN")
        case "epf": return tr("公积金（EPF）", "EPF", "KWSP")
        case "lifeInsurance": return tr("人寿保险／家庭伊斯兰保险", "Life insurance / family takaful", "Insurans hayat / takaful keluarga")
        case "educationMedicalInsurance": return tr("教育与医疗保险", "Education & medical insurance", "Insurans pendidikan & perubatan")
        case "prs": return tr("私人退休计划（PRS）", "Private retirement scheme (PRS)", "Skim persaraan swasta (PRS)")
        case "socso": return tr("社险（SOCSO／EIS）", "SOCSO / EIS", "PERKESO / SIP")
        case "greenHome": return tr("电动车充电与环保家居", "EV charging & green home", "Pengecasan EV & rumah hijau")
        case "tourism": return tr("旅游景点门票", "Tourist attraction tickets", "Tiket tarikan pelancongan")
        case "disabilityEquipment": return tr("残障辅助器材", "Disability support equipment", "Peralatan sokongan OKU")
        case "firstHomeLoan": return tr("首购房贷利息", "First home loan interest", "Faedah pinjaman rumah pertama")
        default: return id
        }
    }
    static func detail(_ id: String) -> String {
        switch id {
        case "lifestyle": return tr("书报、个人电脑／手机／平板、本人网络账单、技能或自我提升课程。", "Books and journals, a personal computer, phone or tablet, your own internet bill, skill or self-improvement courses.", "Buku dan jurnal, komputer, telefon atau tablet peribadi, bil internet sendiri, kursus kemahiran atau peningkatan diri.")
        case "sports": return tr("运动器材（不含运动服鞋）、场地租金、比赛报名费、健身房会员与训练费。", "Sports equipment (not clothing or shoes), facility rental, competition fees, gym membership and training.", "Peralatan sukan (bukan pakaian atau kasut), sewa kemudahan, yuran pertandingan, keahlian gim dan latihan.")
        case "medical": return tr("本人、配偶或子女的严重疾病、生育治疗等医疗费；一般门诊通常不可申报。", "Serious illness, fertility treatment and similar costs for you, your spouse or child. Ordinary clinic visits usually don't qualify.", "Penyakit serius, rawatan kesuburan dan seumpamanya untuk anda, pasangan atau anak. Lawatan klinik biasa biasanya tidak layak.")
        case "parentsMedical": return tr("父母或祖父母的医疗、护理与特殊需要费用，须有收据。", "Medical treatment, care and special needs for your parents or grandparents, with receipts.", "Rawatan, penjagaan dan keperluan khas ibu bapa atau datuk nenek, dengan resit.")
        case "educationSelf": return tr("认可机构的指定课程，或任何领域的硕士／博士。", "Recognised courses at approved institutions, or a master's or doctorate in any field.", "Kursus diiktiraf di institusi diluluskan, atau sarjana atau doktor falsafah dalam apa-apa bidang.")
        case "greenHome": return tr("电动车充电设备与费用、厨余处理机、家用闭路电视等。", "EV charging equipment and fees, food-waste machines, home CCTV and similar.", "Peralatan dan bayaran pengecasan EV, mesin sisa makanan, CCTV rumah dan seumpamanya.")
        case "tourism": return tr("博物馆、主题公园、动物园、国家公园及文化活动门票。", "Entrance to museums, theme parks, zoos, national parks and cultural programmes.", "Masuk ke muzium, taman tema, zoo, taman negara dan program kebudayaan.")
        default: return ""
        }
    }
}

struct TaxReliefLine: Identifiable, Equatable {
    let category: TaxRelief.Category
    /// Everything recorded, before limits.
    let recorded: Int
    /// What can be claimed after this line's limit and its sub-limits.
    let claimable: Int
    let limit: Int?
    let children: [TaxReliefLine]
    var id: String { category.id }
    var remaining: Int? { limit.map { max(0, $0 - claimable) } }
}

struct TaxReliefSuggestion: Identifiable, Equatable {
    let expense: Expense
    let category: String
    /// The word that matched, shown so the person can see why it was suggested.
    let keyword: String
    var id: String { expense.id }
}

extension TaxRelief {
    /// Words that start a street or area in Malaysian payment names, for example "KFC-Jalan Universiti DT".
    /// The name is cut at the first one after the opening word, so the shop name decides and the street doesn't.
    static let addressWords: Set<String> = ["jalan", "jln", "lorong", "lrg", "persiaran", "psn", "lebuh", "lebuhraya", "taman", "tmn",
                                            "bandar", "bdr", "seksyen", "kampung", "kg", "batu", "km"]

    static func words(_ value: String) -> [String] {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
    static func withoutAddress(_ words: [String]) -> [String] {
        guard let cut = words.indices.dropFirst().first(where: { addressWords.contains(words[$0]) }) else { return words }
        return Array(words[..<cut])
    }
    private static func mentions(_ keyword: String, in text: String) -> Bool {
        let isCJK = keyword.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
        return isCJK ? text.contains(keyword) : text.contains(" " + words(keyword).joined(separator: " ") + " ")
    }

    /// Which relief a payment looks like, or nil. Food and drink never qualify, whatever the name says, and
    /// transport only qualifies as EV charging. `kinds` are the ledger categories the person kept for it.
    static func match(merchant: String, description: String = "", note: String = "", itemNames: [String] = [],
                      kinds: [String] = [], available: (Category) -> Bool = { _ in true }) -> (category: String, keyword: String)? {
        let place = withoutAddress(words(merchant)) + withoutAddress(words(description))
        let text = " " + (place + words(note + " " + itemNames.joined(separator: " "))).joined(separator: " ") + " "
        let guessed = guessCategory(place.joined(separator: " "))
        let kept = Set(kinds)
        if guessed == "餐饮" || kept == ["餐饮"] { return nil }
        let isTransport = guessed == "交通" || kept == ["交通"]
        for category in categories where available(category) {
            if isTransport && !category.allowsTransport { continue }
            if category.excludes.contains(where: { mentions($0, in: text) }) { continue }
            if let word = category.keywords.first(where: { mentions($0, in: text) }) { return (category.id, word) }
            if let word = category.weakKeywords.first(where: { mentions($0, in: text) }),
               category.needs.contains(where: { mentions($0, in: text) }) {
                return (category.id, word)
            }
        }
        return nil
    }
}

extension Ledger {
    func taxReliefLimit(_ id: String, year: Int) -> Int? {
        if let value = taxReliefLimits[TaxRelief.limitKey(id, year: year)] { return value }
        return TaxRelief.defaultLimit(id, year: year)
    }
    func taxReliefClaims(year: Int, category: String? = nil) -> [TaxReliefClaim] {
        taxReliefClaims.filter { $0.year == year && (category == nil || $0.category == category) }
            .sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
    }
    func taxReliefLine(_ category: TaxRelief.Category, year: Int) -> TaxReliefLine {
        let own = taxReliefClaims.filter { $0.year == year && $0.category == category.id }.reduce(0) { $0 + $1.cents }
        let children = TaxRelief.children(of: category.id).map { taxReliefLine($0, year: year) }
        let recorded = own + children.reduce(0) { $0 + $1.recorded }
        let combined = own + children.reduce(0) { $0 + $1.claimable }
        let limit = taxReliefLimit(category.id, year: year)
        return TaxReliefLine(category: category, recorded: recorded, claimable: min(combined, limit ?? 0), limit: limit, children: children)
    }
    /// One line per top-level relief available that year, with sub-limits nested.
    func taxReliefSummary(year: Int) -> [TaxReliefLine] {
        TaxRelief.topLevel.filter { taxReliefLimit($0.id, year: year) != nil }.map { taxReliefLine($0, year: year) }
    }
    func taxReliefTotal(year: Int) -> Int { taxReliefSummary(year: year).reduce(0) { $0 + $1.claimable } }

    /// Ledger entries of that year that look like a relief and are not claimed yet. Only a hint: the person decides.
    func taxReliefSuggestions(year: Int, dismissed: Set<String> = []) -> [TaxReliefSuggestion] {
        let claimed = Set(taxReliefClaims.compactMap(\.expenseID))
        let calendar = Calendar.current
        var result: [TaxReliefSuggestion] = []
        for entry in expenses where calendar.component(.year, from: entry.date) == year && !claimed.contains(entry.id)
            && !dismissed.contains(entry.id) && !entry.isLoan && entry.personalSpending > 0 {
            let items = entry.items ?? []
            let kinds = items.isEmpty ? [entry.category] : items.map(\.category)
            if let match = TaxRelief.match(merchant: entry.merchant, description: entry.entryDescription ?? "", note: entry.note ?? "",
                                           itemNames: items.map(\.name), kinds: kinds,
                                           available: { taxReliefLimit($0.id, year: year) != nil }) {
                result.append(TaxReliefSuggestion(expense: entry, category: match.category, keyword: match.keyword))
            }
        }
        return result.sorted { $0.expense.date > $1.expense.date }
    }

    mutating func saveTaxReliefClaim(_ claim: TaxReliefClaim, replacing original: TaxReliefClaim?) throws {
        var next = self
        if let original {
            guard let index = next.taxReliefClaims.firstIndex(where: { $0.id == original.id }), next.taxReliefClaims[index] == original else {
                throw reviewError("记录已改变，请重新打开。", "This record changed. Reopen it.", "Rekod ini berubah. Buka semula.")
            }
            next.taxReliefClaims[index] = claim
        } else {
            guard !next.taxReliefClaims.contains(where: { $0.id == claim.id }) else {
                throw reviewError("记录已存在。", "This record already exists.", "Rekod ini sudah wujud.")
            }
            next.taxReliefClaims.append(claim)
        }
        try next.validateMoneyPlanning()
        self = next
    }
    mutating func deleteTaxReliefClaim(_ claim: TaxReliefClaim) throws {
        guard let index = taxReliefClaims.firstIndex(where: { $0.id == claim.id }), taxReliefClaims[index] == claim else {
            throw reviewError("记录已改变，请重新打开。", "This record changed. Reopen it.", "Rekod ini berubah. Buka semula.")
        }
        taxReliefClaims.remove(at: index)
    }
    /// nil restores the published default.
    mutating func setTaxReliefLimit(_ id: String, year: Int, cents: Int?) throws {
        guard TaxRelief.category(id) != nil, (2000...2100).contains(year) else { throw reviewError("扣税项目无效。", "Invalid relief item.", "Item pelepasan tidak sah.") }
        var next = self
        next.taxReliefLimits[TaxRelief.limitKey(id, year: year)] = cents
        try next.validateMoneyPlanning()
        self = next
    }
    /// Plain-text summary to copy into notes or share before e-Filing. Amounts are what can be claimed after limits.
    func taxReliefReport(year: Int) -> String {
        var lines = [tr("月记 · \(year) 年度扣税项目整理", LocalizedPhrase("YueJi · Tax relief summary for YA \(year)"), "YueJi · Ringkasan pelepasan cukai TT \(year)"), ""]
        for line in taxReliefSummary(year: year) where line.recorded > 0 {
            lines.append(line.category.name + ": " + money(line.claimable) + (line.limit.map { " / " + money($0) } ?? ""))
            for child in line.children where child.recorded > 0 {
                lines.append("  · " + child.category.name + ": " + money(child.claimable))
            }
            for claim in taxReliefClaims(year: year).filter({ $0.category == line.category.id || TaxRelief.category($0.category)?.parent == line.category.id }) {
                lines.append("    - " + claim.date.formatted(date: .numeric, time: .omitted) + " " + claim.title + " " + money(claim.cents))
            }
        }
        lines.append("")
        lines.append(tr("合计", "Total", "Jumlah") + ": " + money(taxReliefTotal(year: year)))
        lines.append(tr("仅供整理参考，请以 LHDN 公布为准并保留收据。", "For your own records. Check LHDN's rules and keep your receipts.", "Untuk rekod sendiri. Semak peraturan LHDN dan simpan resit."))
        return lines.joined(separator: "\n")
    }
}

// MARK: - Warranties

struct WarrantyRecord: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var item: String
    var merchant: String = ""
    var purchasedAt: Date
    var expiresAt: Date
    /// The ledger entry for the purchase, when it was recorded in YueJi.
    var expenseID: String? = nil
    var serialNumber: String = ""
    var note: String = ""
    /// Days before expiry for a reminder at 9:00; nil for no reminder.
    var remindDaysBefore: Int? = 30
    func validate() throws {
        func validDate(_ date: Date) -> Bool { date.timeIntervalSince1970.isFinite && date.timeIntervalSince1970 >= 0 && date.timeIntervalSince1970 < 4_102_444_800 }
        guard !id.isEmpty, id.count <= 100, !item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, item.count <= 200,
              merchant.count <= 200, serialNumber.count <= 200, note.count <= 2000,
              validDate(purchasedAt), validDate(expiresAt), expiresAt >= purchasedAt,
              remindDaysBefore.map({ (0...365).contains($0) }) ?? true,
              (expenseID?.count ?? 0) <= 200, expenseID.map({ !$0.isEmpty }) ?? true else {
            throw reviewError("请检查物品名称和保修日期（到期日不能早于购买日）。", "Check the item name and warranty dates. The end date can't be before the purchase date.", "Semak nama barang dan tarikh waranti. Tarikh tamat tidak boleh sebelum tarikh beli.")
        }
    }
    func daysLeft(now: Date = Date(), calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: expiresAt)).day ?? 0
    }
    func reminderDate(calendar: Calendar = .current) -> Date? {
        guard let lead = remindDaysBefore,
              let day = calendar.date(byAdding: .day, value: -lead, to: calendar.startOfDay(for: expiresAt)) else { return nil }
        return calendar.date(bySettingHour: WarrantyReminders.hour, minute: 0, second: 0, of: day)
    }
}

extension Ledger {
    mutating func saveWarranty(_ record: WarrantyRecord, replacing original: WarrantyRecord?) throws {
        var next = self
        if let original {
            guard let index = next.warranties.firstIndex(where: { $0.id == original.id }), next.warranties[index] == original else {
                throw reviewError("记录已改变，请重新打开。", "This record changed. Reopen it.", "Rekod ini berubah. Buka semula.")
            }
            next.warranties[index] = record
        } else {
            guard !next.warranties.contains(where: { $0.id == record.id }) else {
                throw reviewError("记录已存在。", "This record already exists.", "Rekod ini sudah wujud.")
            }
            next.warranties.append(record)
        }
        try next.validateMoneyPlanning()
        self = next
    }
    mutating func deleteWarranty(_ record: WarrantyRecord) throws {
        guard let index = warranties.firstIndex(where: { $0.id == record.id }), warranties[index] == record else {
            throw reviewError("记录已改变，请重新打开。", "This record changed. Reopen it.", "Rekod ini berubah. Buka semula.")
        }
        warranties.remove(at: index)
    }
}

/// Local reminders before warranties end, kept in line with the ledger like renewal reminders.
enum WarrantyReminders {
    static let prefix = "yueji.warranty."
    static let hour = 9
    /// Leaves room under iOS's 64 pending notifications for renewal and other reminders.
    static let limit = 15

    struct Planned: Equatable {
        let identifier: String
        let fire: Date
        let components: DateComponents
        let title: String
        let body: String
    }
    static func plan(_ ledger: Ledger, now: Date = Date(), calendar: Calendar = .current) -> [Planned] {
        let hidden = UserDefaults.standard.bool(forKey: "hideNotificationDetails")
        let items = ledger.warranties.compactMap { record -> Planned? in
            guard let fire = record.reminderDate(calendar: calendar), fire > now else { return nil }
            let date = record.expiresAt.formatted(date: .abbreviated, time: .omitted)
            let item = record.item
            let body = hidden
                ? tr("有一项保修将在 \(date) 到期。", LocalizedPhrase("A warranty ends on \(date)."), "Satu waranti tamat pada \(date).")
                : tr("\(item) 的保修将在 \(date) 到期，如有问题请尽早联系商家。", LocalizedPhrase("The warranty for \(item) ends on \(date). Contact the seller soon if anything is wrong."), "Waranti untuk \(item) tamat pada \(date). Hubungi penjual segera jika ada masalah.")
            return Planned(identifier: prefix + record.id, fire: fire,
                           components: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire),
                           title: tr("月记 · 保修提醒", "YueJi · Warranty reminder", "YueJi · Peringatan waranti"), body: body)
        }
        return Array(items.sorted { $0.fire < $1.fire }.prefix(limit))
    }
    static func sync(_ ledger: Ledger, now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        let wanted = plan(ledger, now: now)
        let wantedIDs = Set(wanted.map(\.identifier))
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(prefix) }
        let stale = pending.map(\.identifier).filter { !wantedIDs.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        let current = Dictionary(pending.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        for item in wanted {
            if let request = current[item.identifier], let trigger = request.trigger as? UNCalendarNotificationTrigger,
               request.content.body == item.body, trigger.dateComponents == item.components { continue }
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.threadIdentifier = "yueji.warranty"
            try? await center.add(UNNotificationRequest(identifier: item.identifier, content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: item.components, repeats: false)))
        }
    }
}

// MARK: - Net worth

enum NetWorthGroup: String, Codable, CaseIterable, Identifiable {
    case cash, investment, retirement, property, vehicle, otherAsset
    case loan, creditCard, studyLoan, otherDebt
    var id: String { rawValue }
    var isLiability: Bool { [.loan, .creditCard, .studyLoan, .otherDebt].contains(self) }
    var label: String {
        switch self {
        case .cash: return tr("现金与其他存款", "Cash & other deposits", "Tunai & deposit lain")
        case .investment: return tr("投资（股票、基金、ASB）", "Investments (shares, funds, ASB)", "Pelaburan (saham, dana, ASB)")
        case .retirement: return tr("退休金（EPF、PRS）", "Retirement (EPF, PRS)", "Persaraan (KWSP, PRS)")
        case .property: return tr("房产", "Property", "Hartanah")
        case .vehicle: return tr("车辆", "Vehicle", "Kenderaan")
        case .otherAsset: return tr("其他资产", "Other asset", "Aset lain")
        case .loan: return tr("房贷或车贷", "Home or car loan", "Pinjaman rumah atau kereta")
        case .creditCard: return tr("信用卡欠款", "Credit card balance", "Baki kad kredit")
        case .studyLoan: return tr("学贷（PTPTN）", "Study loan (PTPTN)", "Pinjaman pendidikan (PTPTN)")
        case .otherDebt: return tr("其他负债", "Other debt", "Hutang lain")
        }
    }
    var symbol: String {
        switch self {
        case .cash: return "banknote.fill"
        case .investment: return "chart.line.uptrend.xyaxis"
        case .retirement: return "lock.shield.fill"
        case .property: return "house.fill"
        case .vehicle: return "car.fill"
        case .otherAsset: return "shippingbox.fill"
        case .loan: return "building.columns.fill"
        case .creditCard: return "creditcard.fill"
        case .studyLoan: return "graduationcap.fill"
        case .otherDebt: return "minus.circle.fill"
        }
    }
}

/// A balance the person maintains by hand: anything that isn't a YueJi account.
struct NetWorthItem: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var group: NetWorthGroup
    /// Always positive; the group says whether it is owned or owed.
    var cents: Int
    var updatedAt = Date()
    var note: String = ""
    var signedCents: Int { group.isLiability ? -cents : cents }
    func validate() throws {
        guard !id.isEmpty, id.count <= 100, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 100,
              cents >= 0, cents <= 100_000_000_000, note.count <= 1000,
              updatedAt.timeIntervalSince1970.isFinite, updatedAt.timeIntervalSince1970 >= 0 else {
            throw reviewError("请填写名称和不小于零的金额。", "Enter a name and an amount of zero or more.", "Masukkan nama dan amaun sifar atau lebih.")
        }
    }
    /// Values not touched for three months are probably out of date.
    func isStale(now: Date = Date()) -> Bool { now.timeIntervalSince(updatedAt) > 90 * 86_400 }
}

struct NetWorthSnapshot: Equatable {
    struct Account: Identifiable, Equatable { let id: String; let name: String; let cents: Int }
    var accounts: [Account] = []
    var owedToMe = 0
    var iOwe = 0
    var items: [NetWorthItem] = []
    /// Money set aside in savings goals. Already inside accounts, so it is shown but never added again.
    var setAside = 0
    var accountTotal: Int { accounts.reduce(0) { $0 + $1.cents } }
    var assets: Int { accounts.filter { $0.cents > 0 }.reduce(0) { $0 + $1.cents } + owedToMe + items.filter { !$0.group.isLiability }.reduce(0) { $0 + $1.cents } }
    var liabilities: Int { -accounts.filter { $0.cents < 0 }.reduce(0) { $0 + $1.cents } + iOwe + items.filter(\.group.isLiability).reduce(0) { $0 + $1.cents } }
    var total: Int { assets - liabilities }
}

extension Ledger {
    func netWorth() -> NetWorthSnapshot {
        var snapshot = NetWorthSnapshot()
        snapshot.accounts = bankAccounts.map { .init(id: $0.id, name: $0.name, cents: bankBalance($0)) }
        let balances = friendBalances
        snapshot.owedToMe = balances.reduce(0) { $0 + $1.owed }
        snapshot.iOwe = balances.reduce(0) { $0 + $1.payable }
        snapshot.items = netWorthItems.sorted { $0.cents > $1.cents }
        snapshot.setAside = savingsGoals.reduce(0) { $0 + $1.balance }
        return snapshot
    }
    mutating func saveNetWorthItem(_ item: NetWorthItem, replacing original: NetWorthItem?) throws {
        var next = self
        if let original {
            guard let index = next.netWorthItems.firstIndex(where: { $0.id == original.id }), next.netWorthItems[index] == original else {
                throw reviewError("记录已改变，请重新打开。", "This record changed. Reopen it.", "Rekod ini berubah. Buka semula.")
            }
            next.netWorthItems[index] = item
        } else {
            next.netWorthItems.append(item)
        }
        try next.validateMoneyPlanning()
        self = next
    }
    mutating func deleteNetWorthItem(_ item: NetWorthItem) throws {
        guard let index = netWorthItems.firstIndex(where: { $0.id == item.id }), netWorthItems[index] == item else {
            throw reviewError("记录已改变，请重新打开。", "This record changed. Reopen it.", "Rekod ini berubah. Buka semula.")
        }
        netWorthItems.remove(at: index)
    }
}

// MARK: - Month-end cash forecast

/// Not Equatable: PlannedCharge (Features.swift) isn't.
struct CashForecast {
    struct Income: Identifiable, Equatable {
        let source: String
        let date: Date
        let cents: Int
        var id: String { source + "|" + String(date.timeIntervalSince1970) }
    }
    struct Day: Identifiable, Equatable {
        let date: Date
        let balance: Int
        var id: Date { date }
    }
    var start = 0
    var bills: [PlannedCharge] = []
    /// Bills in a foreign currency without a saved exchange rate; not counted.
    var unconvertedBills = 0
    var income: [Income] = []
    /// Typical personal spending per day, from the last 60 days.
    var dailySpending = 0
    /// Days left in the month, including today.
    var days = 0
    var timeline: [Day] = []
    var billTotal: Int { bills.reduce(0) { $0 + ($1.myr ?? 0) } }
    var incomeTotal: Int { income.reduce(0) { $0 + $1.cents } }
    var spendingTotal: Int { dailySpending * days }
    var end: Int { start - billTotal - spendingTotal + incomeTotal }
    var lowest: Day? { timeline.min { $0.balance < $1.balance } }
}

extension Ledger {
    /// Average personal spending per day over the `window` days before today. Recurring bills are left out
    /// because they are forecast one by one; travel books and entries outside the budget are left out too.
    func typicalDailySpending(now: Date = Date(), window: Int = 60, calendar: Calendar = .current) -> Int {
        let today = calendar.startOfDay(for: now)
        guard let from = calendar.date(byAdding: .day, value: -window, to: today) else { return 0 }
        let total = expenses.filter { $0.date >= from && $0.date < today && $0.recurringKey == nil && $0.countsTowardDailyBudget && !$0.isLoan }
            .reduce(0) { $0 + max(0, $1.personalSpending) }
        return total / window
    }
    /// Income recorded by hand that came in at least two of the last three months and hasn't come this month.
    /// The expected day is last time's day; the amount is the smaller recent amount, to stay cautious.
    func expectedIncome(now: Date = Date(), calendar: Calendar = .current) -> [CashForecast.Income] {
        guard let month = calendar.dateInterval(of: .month, for: now) else { return [] }
        let today = calendar.startOfDay(for: now)
        var result: [CashForecast.Income] = []
        let grouped = Dictionary(grouping: incomes.filter { [.salary, .allowance, .partTime].contains($0.kind) }) { friendKey($0.source) }
        for (_, entries) in grouped {
            if entries.contains(where: { month.contains($0.date) }) { continue }
            var recent: [IncomeEntry] = []
            for offset in 1...3 {
                guard let previous = calendar.date(byAdding: .month, value: -offset, to: month.start),
                      let range = calendar.dateInterval(of: .month, for: previous) else { continue }
                if let entry = entries.filter({ range.contains($0.date) }).max(by: { $0.date < $1.date }) { recent.append(entry) }
            }
            guard recent.count >= 2, let last = recent.first else { continue }
            let days = calendar.range(of: .day, in: .month, for: now)?.count ?? 28
            let day = min(calendar.component(.day, from: last.date), days)
            guard let date = calendar.date(byAdding: .day, value: day - 1, to: month.start), date >= today else { continue }
            result.append(.init(source: last.source, date: date, cents: recent.map(\.cents).min() ?? last.cents))
        }
        return result.sorted { $0.date < $1.date }
    }
    func cashForecast(now: Date = Date(), calendar: Calendar = .current) -> CashForecast {
        var forecast = CashForecast()
        forecast.start = bankAccounts.reduce(0) { $0 + bankBalance($1) }
        let bills = upcoming(in: now, now: now)
        forecast.bills = bills.filter { $0.myr != nil }
        forecast.unconvertedBills = bills.count - forecast.bills.count
        forecast.income = expectedIncome(now: now, calendar: calendar)
        forecast.dailySpending = typicalDailySpending(now: now, calendar: calendar)
        guard let month = calendar.dateInterval(of: .month, for: now) else { return forecast }
        let today = calendar.startOfDay(for: now)
        forecast.days = max(0, calendar.dateComponents([.day], from: today, to: month.end).day ?? 0)
        var balance = forecast.start
        var day = today
        while day < month.end {
            let next = calendar.date(byAdding: .day, value: 1, to: day) ?? month.end
            balance -= forecast.dailySpending
            balance -= forecast.bills.filter { $0.date >= day && $0.date < next }.reduce(0) { $0 + ($1.myr ?? 0) }
            balance += forecast.income.filter { $0.date >= day && $0.date < next }.reduce(0) { $0 + $1.cents }
            forecast.timeline.append(.init(date: day, balance: balance))
            day = next
        }
        return forecast
    }
}

// MARK: - Validation

extension Ledger {
    func validateMoneyPlanning() throws {
        guard taxReliefClaims.count <= 5000, Set(taxReliefClaims.map(\.id)).count == taxReliefClaims.count,
              warranties.count <= 2000, Set(warranties.map(\.id)).count == warranties.count,
              netWorthItems.count <= 200, Set(netWorthItems.map(\.id)).count == netWorthItems.count,
              taxReliefLimits.count <= 2000 else { throw LedgerError.invalid("Invalid planning records") }
        for claim in taxReliefClaims { try claim.validate() }
        // A purchase can be split across reliefs, but never claimed for more than it cost.
        let linked = Dictionary(grouping: taxReliefClaims.filter { $0.expenseID != nil }) { $0.expenseID! }
        for (expenseID, claims) in linked {
            if let entry = expenses.first(where: { $0.id == expenseID }), claims.reduce(0, { $0 + $1.cents }) > entry.cents {
                throw reviewError("申报金额不能超过该笔账目的金额。", "Claims can't be more than the entry's amount.", "Tuntutan tidak boleh melebihi amaun rekod.")
            }
        }
        for (key, cents) in taxReliefLimits {
            let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2, let year = Int(parts[0]), (2000...2100).contains(year), TaxRelief.category(parts[1]) != nil,
                  cents >= 0, cents <= 10_000_000_000 else { throw LedgerError.invalid("Invalid tax relief limit") }
        }
        for record in warranties { try record.validate() }
        for item in netWorthItems { try item.validate() }
    }
}
