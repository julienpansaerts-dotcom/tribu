import PhotosUI
import SwiftUI

/// Liste de courses partagée en temps réel : plusieurs listes, rangement par rayon, mode magasin.
struct ShoppingListView: View {
    @Environment(\.theme) private var theme
    @Environment(FamilyStore.self) private var store
    @State private var newItem = ""
    @State private var addUrgent = false
    @State private var editingQuantity: String?
    @State private var editingItem: ShoppingItem?
    @State private var listId: String = UserDefaults.standard.string(forKey: "tribu.shoppingList") ?? ShoppingList.defaultId
    @State private var scanningBarcode = false
    @State private var showSettings = false
    @State private var finishing = false
    @State private var receipt: ReceiptRequest?
    @FocusState private var addFocused: Bool

    private var t: Typography { theme.typography }
    private let urgentColor = Color(hex: 0xD9480F)

    private var listItems: [ShoppingItem] { store.shopping.filter { $0.list == listId } }
    private var urgent: [ShoppingItem] { listItems.filter { !$0.isChecked && $0.isUrgent } }
    private var remaining: [ShoppingItem] { listItems.filter { !$0.isChecked && !$0.isUrgent } }
    private var inCart: [ShoppingItem] { listItems.filter(\.isChecked) }
    private var currentList: ShoppingList { store.shoppingLists.first { $0.id == listId } ?? ShoppingList.defaults[0] }
    private var shopMode: Bool { store.iAmShopping && store.shoppingTrip?.list == listId }
    private var scale: CGFloat { shopMode ? 1.2 : 1 }

    /// Articles restants rangés par rayon, dans l'ordre du magasin.
    private var byAisle: [(aisle: Aisle, items: [ShoppingItem])] {
        let groups = Dictionary(grouping: remaining, by: \.effectiveAisle)
        return store.aisles(for: listId).compactMap { aisle in
            guard let items = groups[aisle], !items.isEmpty else { return nil }
            return (aisle, items.sorted { $0.name.localizedCompare($1.name) == .orderedAscending })
        }
    }

    private let usual = ["Lait", "Pain", "Œufs", "Bananes", "Yaourts", "Beurre", "Pommes", "Café"]

    private var usualSuggestions: [String] {
        guard listId == ShoppingList.defaultId else { return [] }
        let present = Set(store.remainingShopping.map { $0.name.lowercased() })
        return usual.filter { !present.contains($0.lowercased()) }
    }

    private var estimatedTotal: Double {
        (urgent + remaining).compactMap(\.price).reduce(0, +)
    }

    var body: some View {
        List {
            Section {
                header
                    .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 4, trailing: 20))
                listPicker
                    .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 4, trailing: 0))
                tripBanner
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                addField
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                if !usualSuggestions.isEmpty && !shopMode {
                    usualChips
                        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 10, trailing: 0))
                }
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)

            if !urgent.isEmpty {
                Section {
                    ForEach(urgent) { item in row(item) }
                        .onDelete { offsets in store.deleteShopping(offsets.map { urgent[$0] }) }
                } header: {
                    Label("Urgent · \(urgent.count)", systemImage: "exclamationmark.circle.fill")
                        .font(t.headline(13))
                        .foregroundStyle(urgentColor)
                }
                .listRowBackground(urgentColor.opacity(0.12))
            }

            if remaining.isEmpty && inCart.isEmpty && urgent.isEmpty {
                Text("La liste « \(currentList.name) » est vide. Ajoute ce qu'il manque : tout le monde le verra tout de suite.")
                    .font(t.body(16))
                    .foregroundStyle(theme.secondaryText)
                    .listRowBackground(Color.clear)
            }

            ForEach(byAisle, id: \.aisle) { group in
                Section {
                    ForEach(group.items) { item in row(item) }
                        .onDelete { offsets in store.deleteShopping(offsets.map { group.items[$0] }) }
                } header: {
                    Label(group.aisle.label, systemImage: group.aisle.icon)
                        .font(t.headline(12 * scale))
                        .foregroundStyle(theme.secondaryText)
                }
                .listRowBackground(theme.surface)
            }

            if !inCart.isEmpty {
                Section {
                    ForEach(inCart) { item in row(item) }
                        .onDelete { offsets in store.deleteShopping(offsets.map { inCart[$0] }) }
                } header: {
                    HStack {
                        Text("Dans le panier · \(inCart.count)")
                        Spacer()
                        Button("Vider") {
                            withAnimation { store.deleteShopping(inCart) }
                        }
                    }
                    .font(t.headline(13))
                    .foregroundStyle(theme.secondaryText)
                }
                .listRowBackground(theme.surface.opacity(0.6))
            }

            Section {
                Button {
                    receipt = ReceiptRequest(scan: true)
                } label: {
                    Label("Scanner un ticket de caisse", systemImage: "doc.text.viewfinder")
                        .font(t.body(15))
                }
                .listRowBackground(Color.clear)
            } footer: {
                Text("Le ticket devient une dépense « Courses » et le budget du mois se met à jour.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .themedBackground()
        .animation(.snappy, value: store.shopping)
        .onChange(of: listId) { _, value in store.currentShoppingList = value }
        .onChange(of: shopMode, initial: true) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sheet(item: $editingItem) { ShoppingItemEditor(existing: $0) }
        .sheet(isPresented: $scanningBarcode) { BarcodeAddSheet(listId: listId) }
        .sheet(isPresented: $showSettings) { ShoppingSettingsSheet(listId: listId) }
        .sheet(isPresented: $finishing) {
            FinishShoppingSheet(inCart: inCart) { scanReceipt in
                finishing = false
                if scanReceipt { receipt = ReceiptRequest(scan: true) }
            }
            .presentationDetents([.medium])
        }
        .sheet(item: $receipt) { _ in
            ExpenseEditor(existing: nil, prefill: Expense(vendor: currentList.name == "Supermarché" ? "" : currentList.name, amount: 0,
                                                          category: .courses, paidAt: .now, paidByName: store.authorName),
                          startScanning: true)
        }
    }

    // MARK: En-tête

    private var subtitle: String {
        let total = remaining.count + urgent.count
        var text = "\(total) article" + (total > 1 ? "s" : "") + " à prendre"
        if !urgent.isEmpty { text += " · \(urgent.count) urgent" + (urgent.count > 1 ? "s" : "") }
        if estimatedTotal > 0 { text += " · ≈ " + Decimal(estimatedTotal).euros }
        return text
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(currentList.name).font(t.display(44 * (shopMode ? 0.9 : 1)))
                Text(subtitle)
                    .font(t.body(15))
                    .foregroundStyle(theme.secondaryText)
                    .contentTransition(.numericText())
            }
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3").frame(width: 40, height: 40)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Listes et ordre des rayons")
        }
    }

    private var listPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(store.shoppingLists) { list in
                    let count = store.shopping.filter { $0.list == list.id && !$0.isChecked }.count
                    Button {
                        withAnimation(.snappy) { listId = list.id }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: list.icon).font(.caption)
                            Text(list.name).font(t.body(14))
                            if count > 0 {
                                Text("\(count)").font(t.headline(11)).opacity(0.7)
                            }
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(list.id == listId ? theme.text : Color.clear, in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.separator))
                        .foregroundStyle(list.id == listId ? theme.background : theme.text)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.trailing, 16)
        }
    }

    /// Bandeau « Je pars faire les courses » / « Camille est au magasin » / mode magasin.
    @ViewBuilder private var tripBanner: some View {
        if let trip = store.shoppingTrip {
            if store.iAmShopping {
                HStack(spacing: 10) {
                    Image(systemName: "cart.fill")
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Mode magasin").font(t.headline(15))
                        Text("L'écran reste allumé · la famille sait que tu y es").font(t.caption(12)).opacity(0.8)
                    }
                    Spacer()
                    Button("Terminer") { finishing = true }
                        .font(t.headline(14))
                        .buttonStyle(.borderedProminent)
                        .tint(theme.ink)
                }
                .foregroundStyle(theme.ink)
                .padding(12)
                .background(theme.color(for: .courses).opacity(theme.style == .couleurs ? 0.45 : 1),
                            in: RoundedRectangle(cornerRadius: min(theme.cornerRadius, 14), style: .continuous))
            } else {
                let listName = store.shoppingLists.first { $0.id == trip.list }?.name ?? "les courses"
                HStack(spacing: 8) {
                    Circle().fill(urgentColor).frame(width: 8, height: 8)
                    Text("\(trip.shopperName) est au magasin (\(listName)) depuis \(minutes(since: trip.since))")
                        .font(t.body(14))
                    Spacer()
                }
                .padding(.vertical, 6)
            }
        } else {
            Button {
                store.startShopping(list: listId)
            } label: {
                Label("Je pars faire les courses", systemImage: "figure.walk")
                    .font(t.headline(15))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .overlay(RoundedRectangle(cornerRadius: min(theme.cornerRadius, 14), style: .continuous).strokeBorder(theme.separator))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(theme.text)
        }
    }

    private func minutes(since date: Date) -> String {
        let m = max(1, Int(Date.now.timeIntervalSince(date) / 60))
        return m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60)"
    }

    private var addField: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus").foregroundStyle(theme.secondaryText)
            TextField("Ajouter (ex. 3 pommes, 500 g de farine)", text: $newItem)
                .font(t.body(17))
                .focused($addFocused)
                .submitLabel(.done)
                .onSubmit(add)
            Button {
                withAnimation(.snappy) { addUrgent.toggle() }
            } label: {
                Image(systemName: addUrgent ? "exclamationmark.circle.fill" : "exclamationmark.circle")
                    .font(.title3)
                    .foregroundStyle(addUrgent ? urgentColor : (theme.style == .couleurs ? theme.secondaryText : theme.ink.opacity(0.6)))
                    .frame(width: 34, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(addUrgent ? "Urgent activé" : "Marquer comme urgent")
            .sensoryFeedback(.selection, trigger: addUrgent)
            if newItem.isEmpty {
                Button {
                    scanningBarcode = true
                } label: {
                    Image(systemName: "barcode.viewfinder")
                        .font(.title3)
                        .frame(width: 34, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Scanner un code-barres")
            } else {
                Button("Ajouter", action: add)
                    .font(t.headline(15))
                    .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 50)
        .background(theme.color(for: .courses).opacity(theme.style == .couleurs ? 0.25 : 1), in: RoundedRectangle(cornerRadius: min(theme.cornerRadius, 14), style: .continuous))
        // Sur un fond de couleur plein, le texte reste foncé, même en mode sombre.
        .foregroundStyle(theme.style == .couleurs ? theme.text : theme.ink)
    }

    private var usualChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(usualSuggestions, id: \.self) { name in
                    Button {
                        store.addShopping(name: name, quantity: nil, list: listId)
                    } label: {
                        Text(name)
                            .font(t.body(14))
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .overlay(Capsule().strokeBorder(theme.separator, lineWidth: 1))
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.trailing, 16)
        }
    }

    // MARK: Ligne d'article

    private func row(_ item: ShoppingItem) -> some View {
        Button {
            withAnimation(.snappy) { store.toggleShopping(item) }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(theme.text.opacity(item.isChecked ? 0 : 0.6), lineWidth: 1.5)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(theme.text)
                        .opacity(item.isChecked ? 1 : 0)
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(theme.background)
                        .opacity(item.isChecked ? 1 : 0)
                }
                .frame(width: 24 * scale, height: 24 * scale)
                if !item.photoPath.isEmpty {
                    StoredPhoto(path: item.photoPath)
                        .frame(width: 38, height: 38)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 2) {
                    StrikeText(text: item.name, isStruck: item.isChecked, font: t.body(17 * scale), color: theme.text)
                    let details = [item.note, item.origin ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !details.isEmpty {
                        Text(details).font(t.caption(12 * scale)).foregroundStyle(theme.secondaryText).lineLimit(2)
                    }
                }
                Spacer()
                if let price = item.price, !item.isChecked {
                    Text(Decimal(price).euros).font(t.caption(12)).foregroundStyle(theme.secondaryText)
                }
                if item.isUrgent && !item.isChecked {
                    Text("URGENT")
                        .font(t.headline(10))
                        .tracking(0.6)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(urgentColor, in: Capsule())
                        .foregroundStyle(.white)
                }
                quantityButton(item)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: item.isChecked)
        .swipeActions(edge: .leading) {
            if !item.isChecked {
                Button {
                    withAnimation(.snappy) { store.setShoppingUrgent(item, urgent: !item.isUrgent) }
                } label: {
                    Label(item.isUrgent ? "Pas urgent" : "Urgent", systemImage: item.isUrgent ? "exclamationmark.circle" : "exclamationmark.circle.fill")
                }
                .tint(item.isUrgent ? .gray : urgentColor)
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { store.deleteShopping([item]) } label: { Label("Supprimer", systemImage: "trash") }
            Button { editingItem = item } label: { Label("Détails", systemImage: "info.circle") }
                .tint(theme.accent)
        }
        .contextMenu {
            Button("Détails, note, prix, photo…", systemImage: "info.circle") { editingItem = item }
            if !item.isChecked {
                Button(item.isUrgent ? "Retirer l'urgence" : "Marquer comme urgent", systemImage: "exclamationmark.circle") {
                    store.setShoppingUrgent(item, urgent: !item.isUrgent)
                }
            }
        }
    }

    /// Quantité de l'article : un toucher ouvre le sélecteur.
    @ViewBuilder private func quantityButton(_ item: ShoppingItem) -> some View {
        if item.isChecked {
            if let quantity = item.quantity {
                Text(IngredientParser.display(quantity)).font(t.headline(14)).foregroundStyle(theme.secondaryText)
            }
        } else {
            Button {
                editingQuantity = item.id
            } label: {
                Group {
                    if let quantity = item.quantity {
                        Text(IngredientParser.display(quantity)).font(t.headline(14 * scale))
                    } else {
                        Image(systemName: "number").font(.footnote.weight(.semibold))
                    }
                }
                .padding(.horizontal, 10)
                .frame(minWidth: 36, minHeight: 30)
                .background(theme.background.opacity(0.6), in: Capsule())
                .overlay(Capsule().strokeBorder(theme.separator))
                .foregroundStyle(item.quantity == nil ? theme.secondaryText : theme.text)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.quantity.map { "Quantité : \($0)" } ?? "Choisir la quantité")
            .popover(isPresented: Binding(
                get: { editingQuantity == item.id },
                set: { if !$0 { editingQuantity = nil } }
            )) {
                QuantityPicker(item: item) { editingQuantity = nil }
                    .presentationCompactAdaptation(.popover)
            }
        }
    }

    private func add() {
        store.currentShoppingList = listId
        store.addShoppingText(newItem, urgent: addUrgent)
        newItem = ""
        addUrgent = false
        addFocused = true
    }
}

/// Demande d'ouverture de l'éditeur de dépense pour un ticket de caisse.
struct ReceiptRequest: Identifiable {
    let id = UUID()
    var scan: Bool
}

/// Sélecteur de quantité : − / + et unité.
private struct QuantityPicker: View {
    let item: ShoppingItem
    let onDone: () -> Void
    @Environment(\.theme) private var theme
    @Environment(FamilyStore.self) private var store
    @State private var amount: Double = 1
    @State private var unit = ""

    private let units = ["", "g", "kg", "ml", "cl", "l", "paquet", "bouteille", "boîte", "pot", "sachet", "tranche"]

    private var step: Double {
        switch unit {
        case "g", "ml": return amount < 100 ? 25 : 100
        case "kg", "l": return 0.5
        case "cl": return 5
        default: return 1
        }
    }

    private var label: String {
        let number = IngredientParser.format(amount)
        if unit.isEmpty { return "×" + number }
        let plural = amount > 1 && ["paquet", "bouteille", "boîte", "pot", "sachet", "tranche"].contains(unit) ? "s" : ""
        return number + " " + unit + plural
    }

    var body: some View {
        VStack(spacing: 14) {
            Text(item.name).font(theme.typography.headline(15)).lineLimit(1)
            HStack(spacing: 18) {
                stepButton("minus") { amount = max(0, amount - step) }
                    .disabled(amount <= 0)
                Text(label)
                    .font(theme.typography.number(26))
                    .contentTransition(.numericText())
                    .frame(minWidth: 110)
                stepButton("plus") { amount += step }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(units, id: \.self) { value in
                        Button {
                            withAnimation(.snappy) {
                                if unit != value {
                                    unit = value
                                    switch value {
                                    case "g", "ml": amount = 500
                                    case "kg", "l": amount = 1
                                    case "cl": amount = 50
                                    default: amount = max(1, amount.rounded())
                                    }
                                }
                            }
                        } label: {
                            Text(value.isEmpty ? "pièces" : value)
                                .font(theme.typography.body(13))
                                .padding(.horizontal, 10)
                                .frame(height: 30)
                                .background(unit == value ? theme.text : Color.clear, in: Capsule())
                                .overlay(Capsule().strokeBorder(theme.separator))
                                .foregroundStyle(unit == value ? theme.background : theme.text)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 2)
            }
            HStack {
                if item.quantity != nil {
                    Button("Retirer", role: .destructive) {
                        store.setShoppingQuantity(item, quantity: nil)
                        onDone()
                    }
                }
                Spacer()
                Button {
                    store.setShoppingQuantity(item, quantity: amount <= 0 ? nil : (unit.isEmpty ? IngredientParser.format(amount) : label))
                    onDone()
                } label: {
                    Text("OK").font(theme.typography.headline(16)).frame(minWidth: 60, minHeight: 36)
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.text)
            }
        }
        .padding(16)
        .frame(width: 300)
        .sensoryFeedback(.selection, trigger: amount)
        .onAppear(perform: load)
    }

    private func stepButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(theme.surface, in: Circle())
        }
        .buttonStyle(.plain)
    }

    private func load() {
        guard let quantity = item.quantity else { return }
        let parsed = IngredientParser.parse(quantity + " x")
        amount = parsed.amount ?? 1
        let base = parsed.unit
        if base.isEmpty {
            // « 2 paquets », « 1 bouteille » : unité écrite en toutes lettres.
            unit = units.first { !$0.isEmpty && $0.count > 2 && quantity.contains($0) } ?? ""
        } else {
            unit = units.first { !$0.isEmpty && base == $0 } ?? ""
        }
    }
}
