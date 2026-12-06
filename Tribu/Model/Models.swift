import Foundation

/// Une personne de la famille. Elle peut avoir un compte dans l'app (adulte) ou non (jeune enfant).
struct Person: Identifiable, Hashable {
    let id: String
    var linkedUid: String? = nil
    var firstName: String
    var colorHex: UInt32
    var birthDate: Date?
    var bloodType: String?
    var allergies: [String]
    var notes: [String]
    var sizes: [SizeEntry]
    var growth: [GrowthPoint]
    var documents: [IdentityDocument] = []

    var initial: String { String(firstName.prefix(1)).uppercased() }

    var isChild: Bool {
        guard let birthDate else { return false }
        return (Calendar.current.dateComponents([.year], from: birthDate, to: .now).year ?? 99) < 16
    }

    var ageText: String? {
        guard let birthDate else { return nil }
        let parts = Calendar.current.dateComponents([.year, .month], from: birthDate, to: .now)
        let years = parts.year ?? 0
        let months = parts.month ?? 0
        if years < 2 { return "\(years * 12 + months) mois" }
        return months > 0 ? "\(years) ans \(months) mois" : "\(years) ans"
    }
}

/// Une taille ou une mesure : pointure, pantalon, pull…
struct SizeEntry: Identifiable, Hashable {
    let id: String
    var label: String
    var value: String
    var detail: String?
    var previousValue: String?
    var updatedAt: Date
    var updatedBy: String
}

/// Un modèle de taille proposé à l'ajout, avec un exemple de valeur.
struct SizeTemplate: Identifiable, Hashable {
    let label: String
    let hint: String
    var id: String { label }

    init(_ label: String, _ hint: String) {
        self.label = label
        self.hint = hint
    }
}

enum SizeTemplates {
    static let adult: [SizeTemplate] = [
        SizeTemplate("Pull", "M ou 38"), SizeTemplate("T-shirt", "S"), SizeTemplate("Chemise", "41 (col)"), SizeTemplate("Pantalon", "38 ou W29 L32"),
        SizeTemplate("Jean", "W30 L32"), SizeTemplate("Short", "38"), SizeTemplate("Robe", "38"), SizeTemplate("Jupe", "38"), SizeTemplate("Veste", "M"),
        SizeTemplate("Manteau", "M"), SizeTemplate("Chaussures", "39"), SizeTemplate("Chaussettes", "39-42"), SizeTemplate("Sous-vêtements", "M"),
        SizeTemplate("Soutien-gorge", "85B"), SizeTemplate("Pyjama", "M"), SizeTemplate("Maillot de bain", "38"), SizeTemplate("Gants", "7"),
        SizeTemplate("Bague", "52"), SizeTemplate("Chapeau", "57 cm"), SizeTemplate("Ceinture", "90"),
    ]

    static let child: [SizeTemplate] = [
        SizeTemplate("Haut", "104 ou 4 ans"), SizeTemplate("Pantalon", "104"), SizeTemplate("Body", "86"), SizeTemplate("Pyjama", "4 ans"),
        SizeTemplate("Chaussures", "27"), SizeTemplate("Chaussons", "26"), SizeTemplate("Bottes", "27"), SizeTemplate("Manteau", "104"),
        SizeTemplate("Combinaison de ski", "110"), SizeTemplate("Bonnet", "52 cm"), SizeTemplate("Gants", "3-4 ans"),
        SizeTemplate("Maillot de bain", "4 ans"), SizeTemplate("Couches", "T4"), SizeTemplate("Chaussettes", "27-30"),
    ]
}

/// Papier d'identité ou document à renouveler (carte d'identité, passeport, Kids-ID…).
struct IdentityDocument: Identifiable, Hashable {
    static let kinds = ["Carte d'identité (eID)", "Kids-ID", "Passeport", "Permis de conduire", "Carte européenne d'assurance maladie", "Autre"]

    var id: String = UUID().uuidString
    var kind: String
    var number: String = ""
    var expiresAt: Date?

    var daysLeft: Int? {
        guard let expiresAt else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: expiresAt).day
    }
}

/// Un point de la courbe de croissance.
struct GrowthPoint: Identifiable, Hashable {
    var id: String = UUID().uuidString
    var date: Date
    var heightCm: Double?
    var weightKg: Double?
}

/// Ce qui se passe aujourd'hui : rappel, rendez-vous ou repas.
struct AgendaItem: Identifiable, Hashable {
    enum Kind: Hashable { case reminder, event, meal }

    let id: String
    var time: String
    var title: String
    var detail: String
    var kind: Kind
    var personId: String?
    var isDone: Bool = false
    /// Identifiant du rappel, de l'événement ou du repas d'origine.
    var sourceId: String = ""
    var sortDate: Date = .now
}

/// Un article de la liste de courses.
struct ShoppingItem: Identifiable, Hashable {
    let id: String
    var name: String
    var quantity: String?
    var origin: String?
    var isChecked: Bool = false
    /// À acheter au plus vite : affiché en tête de liste et signalé aux autres membres.
    var isUrgent: Bool = false
    /// Liste à laquelle l'article appartient (Supermarché, Pharmacie…).
    var list: String = ShoppingList.defaultId
    /// Rayon choisi à la main ; vide = deviné à partir du nom.
    var aisle: String = ""
    /// Marque, précision (« bio », « la verte »…).
    var note: String = ""
    /// Prix estimé pour la ligne, en euros.
    var price: Double?
    /// Photo du produit (chemin dans le stockage Firebase).
    var photoPath: String = ""
    var barcode: String = ""

    var effectiveAisle: Aisle { Aisle(rawValue: aisle) ?? Aisle.guess(name) }
}

/// Une liste de courses (un magasin ou un type de magasin).
struct ShoppingList: Identifiable, Hashable {
    static let defaultId = "supermarche"
    static let defaults: [ShoppingList] = [
        ShoppingList(id: "supermarche", name: "Supermarché", icon: "cart"),
        ShoppingList(id: "pharmacie", name: "Pharmacie", icon: "cross.case"),
        ShoppingList(id: "brico", name: "Brico", icon: "hammer"),
    ]

    let id: String
    var name: String
    var icon: String

    var data: [String: Any] { ["id": id, "name": name, "icon": icon] }

    init(id: String, name: String, icon: String) {
        self.id = id
        self.name = name
        self.icon = icon
    }

    init?(data: [String: Any]) {
        guard let id = data["id"] as? String, let name = data["name"] as? String else { return nil }
        self.init(id: id, name: name, icon: data["icon"] as? String ?? "cart")
    }
}

/// Rayons d'un magasin, devinés à partir du nom de l'article.
enum Aisle: String, CaseIterable, Identifiable {
    case fruitsLegumes, boulangerie, cremerie, boucherie, poissonnerie, traiteur, epicerieSalee, epicerieSucree
    case boissons, surgeles, bebe, hygiene, entretien, animaux, maison, pharmacie, autre

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fruitsLegumes: return "Fruits et légumes"
        case .boulangerie: return "Boulangerie"
        case .cremerie: return "Crèmerie"
        case .boucherie: return "Boucherie"
        case .poissonnerie: return "Poissonnerie"
        case .traiteur: return "Traiteur"
        case .epicerieSalee: return "Épicerie salée"
        case .epicerieSucree: return "Épicerie sucrée"
        case .boissons: return "Boissons"
        case .surgeles: return "Surgelés"
        case .bebe: return "Bébé"
        case .hygiene: return "Hygiène"
        case .entretien: return "Entretien"
        case .animaux: return "Animaux"
        case .maison: return "Maison et bricolage"
        case .pharmacie: return "Pharmacie"
        case .autre: return "Autre"
        }
    }

    var icon: String {
        switch self {
        case .fruitsLegumes: return "carrot"
        case .boulangerie: return "birthday.cake"
        case .cremerie: return "drop"
        case .boucherie: return "flame"
        case .poissonnerie: return "fish"
        case .traiteur: return "takeoutbag.and.cup.and.straw"
        case .epicerieSalee: return "takeoutbag.and.cup.and.straw.fill"
        case .epicerieSucree: return "cup.and.saucer"
        case .boissons: return "waterbottle"
        case .surgeles: return "snowflake"
        case .bebe: return "figure.and.child.holdinghands"
        case .hygiene: return "bubbles.and.sparkles"
        case .entretien: return "spray.sparkle"
        case .animaux: return "pawprint"
        case .maison: return "hammer"
        case .pharmacie: return "cross.case"
        case .autre: return "basket"
        }
    }

    /// Ordre par défaut, celui d'un supermarché belge typique.
    static let defaultOrder: [Aisle] = [
        .fruitsLegumes, .boulangerie, .boucherie, .poissonnerie, .traiteur, .cremerie, .epicerieSalee,
        .epicerieSucree, .boissons, .surgeles, .bebe, .hygiene, .entretien, .animaux, .maison, .pharmacie, .autre,
    ]

    private static let keywords: [(Aisle, [String])] = [
        (.bebe, ["lange", "couche", "lait infantile", "petit pot", "lingette", "biberon", "tetine"]),
        (.surgeles, ["surgele", "glace", "frites surgelees", "pizza surgelee", "creme glacee"]),
        (.fruitsLegumes, ["pomme", "poire", "banane", "orange", "citron", "fraise", "framboise", "raisin", "kiwi", "ananas", "mangue",
                          "melon", "peche", "abricot", "prune", "cerise", "clementine", "mandarine", "avocat", "tomate", "salade",
                          "laitue", "carotte", "oignon", "echalote", "ail", "poireau", "courgette", "aubergine", "poivron",
                          "concombre", "brocoli", "chou", "epinard", "haricot vert", "champignon", "pomme de terre", "patate",
                          "celeri", "radis", "betterave", "potiron", "butternut", "persil", "basilic", "coriandre", "menthe",
                          "ciboulette", "gingembre", "fruit", "legume", "endive", "chicon", "navet", "fenouil", "asperge"]),
        (.boulangerie, ["pain", "baguette", "croissant", "pistolet", "brioche", "couque", "sandwich", "pain gris", "cramique", "pita", "wrap"]),
        (.cremerie, ["lait", "yaourt", "yogourt", "fromage", "beurre", "creme", "oeuf", "skyr", "fromage blanc", "mozzarella", "parmesan",
                     "emmental", "gouda", "feta", "ricotta", "mascarpone", "kefir", "margarine", "dessert lacte"]),
        (.boucherie, ["viande", "poulet", "boeuf", "porc", "veau", "agneau", "hache", "steak", "saucisse", "jambon", "lard", "dinde",
                      "escalope", "boulette", "filet americain", "roti", "cote", "merguez", "chipolata", "salami", "charcuterie"]),
        (.poissonnerie, ["poisson", "saumon", "cabillaud", "thon frais", "crevette", "moule", "scampi", "truite", "colin", "dorade"]),
        (.traiteur, ["traiteur", "salade composee", "quiche", "hummus", "houmous", "tapenade", "plat prepare", "lasagne", "sushi"]),
        (.epicerieSucree, ["sucre", "chocolat", "biscuit", "gateau", "confiture", "miel", "cereale", "muesli", "pate a tartiner", "nutella",
                           "speculoos", "cafe", "the", "cacao", "bonbon", "compote", "sirop", "farine", "levure", "vanille", "cookie"]),
        (.epicerieSalee, ["pate", "spaghetti", "riz", "semoule", "quinoa", "lentille", "pois chiche", "conserve", "boite", "sauce", "ketchup",
                          "mayonnaise", "moutarde", "huile", "vinaigre", "sel", "poivre", "epice", "curry", "bouillon", "chips", "olive",
                          "thon", "sardine", "soupe", "noix", "cacahuete", "amande", "tomate pelee", "concentre", "coulis", "crackers"]),
        (.boissons, ["eau", "jus", "soda", "coca", "biere", "vin", "limonade", "ice tea", "sirop", "lait d'avoine", "boisson", "champagne", "cidre"]),
        (.hygiene, ["dentifrice", "brosse a dent", "shampoing", "shampooing", "gel douche", "savon", "deodorant", "deo", "rasoir", "coton",
                    "mouchoir", "papier toilette", "pq", "serviette hygienique", "tampon", "creme solaire", "maquillage", "gel"]),
        (.entretien, ["lessive", "adoucissant", "liquide vaisselle", "pastille lave-vaisselle", "eponge", "sac poubelle", "javel", "nettoyant",
                      "essuie-tout", "papier alu", "film alimentaire", "sopalin", "detergent", "vinaigre blanc", "sel lave-vaisselle"]),
        (.animaux, ["croquette", "patee", "litiere", "chat", "chien"]),
        (.pharmacie, ["paracetamol", "dafalgan", "ibuprofene", "sirop pour la toux", "pansement", "thermometre", "vitamine", "serum physiologique"]),
        (.maison, ["ampoule", "pile", "vis", "clou", "colle", "peinture", "scotch", "ruban", "outil", "rallonge", "multiprise", "chargeur"]),
    ]

    static func guess(_ name: String) -> Aisle {
        let text = " " + name.lowercased().replacingOccurrences(of: "œ", with: "oe")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr_BE")) + " "
        var best: (aisle: Aisle, length: Int)?
        for (aisle, words) in keywords {
            for word in words where text.contains(" " + word) {
                if best == nil || word.count > best!.length { best = (aisle, word.count) }
            }
        }
        return best?.aisle ?? .autre
    }
}

/// Qui est en train de faire les courses.
struct ShoppingTrip: Hashable {
    var shopperName: String
    var shopperUid: String
    var list: String
    var since: Date
}

