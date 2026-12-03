import PhotosUI
import SwiftUI
import Vision
import VisionKit

// MARK: - Photo stockée dans Firebase

/// Affiche une photo rangée dans le stockage de la tribu.
struct StoredPhoto: View {
    let path: String
    @Environment(FamilyStore.self) private var store
    @State private var url: URL?

    var body: some View {
        Color.gray.opacity(0.15)
            .overlay {
                if let url {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase { image.resizable().scaledToFill().allowsHitTesting(false) }
                    }
                } else {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: path) { url = await store.remote?.imageURL(path: path) }
    }
}

// MARK: - Détails d'un article

/// Détails d'un article : nom, quantité, liste, rayon, note ou marque, prix, photo.
struct ShoppingItemEditor: View {
    let existing: ShoppingItem
    @Environment(\.dismiss) private var dismiss
    @Environment(FamilyStore.self) private var store
    @State private var item: ShoppingItem
    @State private var priceText = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var newPhoto: UIImage?
    @State private var saving = false

    init(existing: ShoppingItem) {
        self.existing = existing
        _item = State(initialValue: existing)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Article", text: $item.name)
                    TextField("Quantité (ex. 2, 500 g)", text: Binding(get: { item.quantity ?? "" }, set: { item.quantity = $0.isEmpty ? nil : $0 }))
                    TextField("Note, marque (« bio », « la verte »…)", text: $item.note, axis: .vertical)
                    Toggle("Urgent", isOn: $item.isUrgent)
                }
                Section {
                    Picker("Liste", selection: $item.list) {
                        ForEach(store.shoppingLists) { Label($0.name, systemImage: $0.icon).tag($0.id) }
                    }
                    Picker("Rayon", selection: $item.aisle) {
                        Text("Automatique (\(Aisle.guess(item.name).label))").tag("")
                        ForEach(Aisle.defaultOrder) { Label($0.label, systemImage: $0.icon).tag($0.rawValue) }
                    }
                }
                Section {
                    HStack {
                        Text("Prix estimé")
                        Spacer()
                        TextField("—", text: $priceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                        Text("€").foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Le prix est retenu pour la prochaine fois que l'article est ajouté.")
                }
                Section("Photo du produit") {
                    if let newPhoto {
                        Image(uiImage: newPhoto).resizable().scaledToFit().frame(maxHeight: 180)
                    } else if !item.photoPath.isEmpty {
                        StoredPhoto(path: item.photoPath).frame(height: 180)
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(item.photoPath.isEmpty && newPhoto == nil ? "Ajouter une photo" : "Changer la photo", systemImage: "camera")
                    }
                    if !item.photoPath.isEmpty || newPhoto != nil {
                        Button("Retirer la photo", role: .destructive) {
                            newPhoto = nil
                            item.photoPath = ""
                        }
                    }
                }
                if !item.barcode.isEmpty {
                    Section { LabeledContent("Code-barres", value: item.barcode) }
                }
            }
            .navigationTitle("Article")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Enregistrer") { Task { await save() } }
                            .disabled(item.name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .onAppear { priceText = existing.price.map(IngredientParser.format) ?? "" }
            .onChange(of: photoItem) { _, picked in
                guard let picked else { return }
                Task {
                    if let data = try? await picked.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        await MainActor.run { newPhoto = image }
                    }
                }
            }
        }
    }

    private func save() async {
        saving = true
        item.name = item.name.trimmingCharacters(in: .whitespaces)
        item.price = Double(priceText.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "€", with: "").trimmingCharacters(in: .whitespaces))
        if let newPhoto, let data = newPhoto.jpegData(compressionQuality: 0.6), let remote = store.remote,
           let path = try? await remote.uploadImage(data, name: "shopping/\(item.id).jpg") {
            item.photoPath = path
        }
        if item.isUrgent != existing.isUrgent {
            store.setShoppingUrgent(existing, urgent: item.isUrgent)
        }
        store.updateShoppingItem(item)
        saving = false
        dismiss()
    }
}

// MARK: - Code-barres

/// Produit trouvé dans Open Food Facts (base libre et gratuite).
struct ScannedProduct: Equatable {
    var barcode: String
    var name: String
    var brand: String
    var quantity: String
    var aisle: Aisle

    static func lookup(_ barcode: String) async -> ScannedProduct? {
        let fields = "product_name,product_name_fr,generic_name_fr,brands,quantity,categories_tags"
        guard let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(barcode).json?fields=\(fields)") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Tribu - application familiale iOS", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["status"] as? NSNumber)?.intValue == 1,
              let product = json["product"] as? [String: Any] else { return nil }
        let name = [product["product_name_fr"], product["product_name"], product["generic_name_fr"]]
            .compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
        guard !name.isEmpty else { return nil }
        let brand = (product["brands"] as? String)?.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        let categories = (product["categories_tags"] as? [String] ?? []).joined(separator: " ")
            .replacingOccurrences(of: "en:", with: " ").replacingOccurrences(of: "fr:", with: " ").replacingOccurrences(of: "-", with: " ")
        var aisle = Aisle.guess(name)
        if aisle == .autre {
            let mapped: [(String, Aisle)] = [("dairies", .cremerie), ("cheeses", .cremerie), ("meats", .boucherie), ("fishes", .poissonnerie),
                                             ("beverages", .boissons), ("frozen", .surgeles), ("baby", .bebe), ("breads", .boulangerie),
                                             ("fruits", .fruitsLegumes), ("vegetables", .fruitsLegumes), ("snacks", .epicerieSucree),
                                             ("sweet", .epicerieSucree), ("breakfasts", .epicerieSucree), ("pastas", .epicerieSalee),
                                             ("cereals", .epicerieSucree), ("condiments", .epicerieSalee), ("sauces", .epicerieSalee),
                                             ("canned", .epicerieSalee), ("pet", .animaux), ("hygiene", .hygiene), ("cleaning", .entretien)]
            aisle = mapped.first { categories.contains($0.0) }?.1 ?? .autre
        }
        return ScannedProduct(barcode: barcode, name: name, brand: brand, quantity: product["quantity"] as? String ?? "", aisle: aisle)
    }
}

/// Scanner de code-barres : on vise l'emballage, Tribu retrouve le produit et l'ajoute à la liste.
struct BarcodeAddSheet: View {
    let listId: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @Environment(FamilyStore.self) private var store
    @State private var code: String?
    @State private var product: ScannedProduct?
    @State private var looking = false
    @State private var notFound = false
    @State private var manualName = ""
    @State private var added: [String] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if BarcodeScanner.isAvailable {
                    BarcodeScanner(paused: code != nil) { scanned in
                        guard code == nil else { return }
                        code = scanned
                        Task { await lookup(scanned) }
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    ContentUnavailableView("Scanner indisponible", systemImage: "barcode.viewfinder",
                                           description: Text("Cet appareil ne permet pas de scanner les codes-barres."))
                }
                resultCard
            }
            .navigationTitle("Scanner un produit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Terminé") { dismiss() } }
            }
        }
    }

    @ViewBuilder private var resultCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if looking {
                HStack { ProgressView(); Text("Recherche du produit…") }
            } else if let product {
                Text(product.name).font(theme.typography.title(20))
                Text([product.brand, product.quantity, product.aisle.label].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(theme.typography.caption(13)).foregroundStyle(.secondary)
                HStack {
                    Button("Ignorer") { reset() }
                    Spacer()
                    Button {
                        store.addShopping(name: product.name, quantity: nil, list: listId, note: product.brand,
                                          barcode: product.barcode, aisle: product.aisle.rawValue)
                        added.append(product.name)
                        reset()
                    } label: {
                        Label("Ajouter", systemImage: "plus").font(theme.typography.headline(16))
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if notFound {
                Text("Produit inconnu (\(code ?? "")). Donne-lui un nom :").font(theme.typography.body(15))
                HStack {
                    TextField("Nom du produit", text: $manualName).textFieldStyle(.roundedBorder)
                    Button("Ajouter") {
                        store.addShopping(name: manualName, quantity: nil, list: listId, barcode: code ?? "")
                        added.append(manualName)
                        reset()
                    }
                    .disabled(manualName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } else {
                Text(added.isEmpty ? "Vise le code-barres d'un emballage (le pot de confiture vide, par exemple)."
                     : "Ajouté : " + added.joined(separator: ", "))
                    .font(theme.typography.body(15))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial)
    }

    private func lookup(_ barcode: String) async {
        looking = true
        let found = await ScannedProduct.lookup(barcode)
        looking = false
        if let found { product = found } else { notFound = true }
    }

    private func reset() {
        product = nil
        notFound = false
        manualName = ""
        code = nil
    }
}

/// Lecteur de codes-barres d'Apple (VisionKit).
struct BarcodeScanner: UIViewControllerRepresentable {
    var paused: Bool
    let onCode: (String) -> Void

    static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
            qualityLevel: .balanced,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        try? controller.startScanning()
        return controller
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        context.coordinator.parent = self
        if paused {
            if controller.isScanning { controller.stopScanning() }
        } else if !controller.isScanning {
            try? controller.startScanning()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var parent: BarcodeScanner
        init(parent: BarcodeScanner) { self.parent = parent }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let barcode) = item, let value = barcode.payloadStringValue {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    parent.onCode(value)
                    return
                }
            }
        }
    }
}

// MARK: - Réglages des listes

/// Listes (ajouter, renommer, supprimer) et ordre des rayons de la liste ouverte.
struct ShoppingSettingsSheet: View {
    let listId: String
    @Environment(\.dismiss) private var dismiss
    @Environment(FamilyStore.self) private var store
    @Environment(AppModel.self) private var model
    @State private var lists: [ShoppingList] = []
    @State private var aisles: [Aisle] = []
    @State private var newList = ""

    private let icons = ["cart", "cross.case", "hammer", "leaf", "fork.knife", "bag", "gift", "pawprint", "tshirt", "book"]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach($lists) { $list in
                        HStack {
                            Menu {
                                ForEach(icons, id: \.self) { icon in
                                    Button { list.icon = icon } label: { Label(icon, systemImage: icon) }
                                }
                            } label: {
                                Image(systemName: list.icon).frame(width: 28)
                            }
                            TextField("Nom", text: $list.name)
                        }
                    }
                    .onDelete { offsets in
                        lists.remove(atOffsets: offsets)
                        if lists.isEmpty { lists = [ShoppingList.defaults[0]] }
                    }
                    .onMove { lists.move(fromOffsets: $0, toOffset: $1) }
                    HStack {
                        TextField("Nouvelle liste (ex. Boucher)", text: $newList)
                        Button("Ajouter") {
                            let name = newList.trimmingCharacters(in: .whitespaces)
                            guard !name.isEmpty else { return }
                            lists.append(ShoppingList(id: UUID().uuidString.prefix(8).lowercased(), name: name, icon: "bag"))
                            newList = ""
                        }
                        .disabled(newList.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("Listes")
                } footer: {
                    Text("Supprimer une liste ne supprime pas ses articles : ils restent dans la base et réapparaissent si la liste est recréée.")
                }
                Section {
                    ForEach(aisles) { aisle in
                        Label(aisle.label, systemImage: aisle.icon)
                    }
                    .onMove { aisles.move(fromOffsets: $0, toOffset: $1) }
                } header: {
                    Text("Ordre des rayons · \(store.shoppingLists.first { $0.id == listId }?.name ?? "")")
                } footer: {
                    Text("Glisse les rayons dans l'ordre où tu les parcours dans ton magasin.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Listes et rayons")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        var order = store.aisleOrder
                        order[listId] = aisles.map(\.rawValue)
                        store.saveShoppingSettings(lists: lists, aisleOrder: order)
                        dismiss()
                    }
                    .disabled(!model.isParent)
                }
            }
            .onAppear {
                lists = store.shoppingLists
                aisles = store.aisles(for: listId)
            }
        }
    }
}

// MARK: - Fin des courses

/// « Terminer » : vider le panier, scanner le ticket, prévenir que c'est fini.
struct FinishShoppingSheet: View {
    let inCart: [ShoppingItem]
    let onDone: (_ scanReceipt: Bool) -> Void
    @Environment(\.theme) private var theme
    @Environment(FamilyStore.self) private var store
    @State private var clearCart = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Courses terminées ?").font(theme.typography.display(30))
            Text("\(inCart.count) article\(inCart.count > 1 ? "s" : "") dans le panier.")
                .font(theme.typography.body(16))
                .foregroundStyle(theme.secondaryText)
            Toggle("Retirer les articles achetés de la liste", isOn: $clearCart)
            Button {
                finish(scan: true)
            } label: {
                Label("Terminer et scanner le ticket", systemImage: "doc.text.viewfinder")
                    .font(theme.typography.headline(16))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(theme.text, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(theme.background)
            }
            .buttonStyle(.plain)
            Button {
                finish(scan: false)
            } label: {
                Text("Terminer sans ticket")
                    .font(theme.typography.headline(16))
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.plain)
        }
        .padding(24)
    }

    private func finish(scan: Bool) {
        if clearCart { store.deleteShopping(inCart) }
        store.stopShopping()
        store.post("a terminé les courses (\(inCart.count) article\(inCart.count > 1 ? "s" : ""))", icon: "cart")
        onDone(scan)
    }
}
