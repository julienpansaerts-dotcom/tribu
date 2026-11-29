import SwiftUI

/// Liste de courses partagée en temps réel.
struct ShoppingListView: View {
    @Environment(\.theme) private var theme
    @Environment(FamilyStore.self) private var store
    @State private var newItem = ""
    @State private var addUrgent = false
    @FocusState private var addFocused: Bool

    private var t: Typography { theme.typography }
    private var remaining: [ShoppingItem] { store.shopping.filter { !$0.isChecked && !$0.isUrgent } }
    private var urgent: [ShoppingItem] { store.urgentShopping }
    private let urgentColor = Color(hex: 0xD9480F)
    private var inCart: [ShoppingItem] { store.shopping.filter { $0.isChecked } }

    private let usual = ["Lait", "Pain", "Œufs", "Bananes", "Yaourts", "Beurre", "Pommes", "Café"]

    private var usualSuggestions: [String] {
        let present = Set(store.remainingShopping.map { $0.name.lowercased() })
        return usual.filter { !present.contains($0.lowercased()) }
    }

    var body: some View {
        List {
                Section {
                    header
                        .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 4, trailing: 20))
                    addField
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    usualChips
                        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 10, trailing: 0))
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

                if !urgent.isEmpty {
                    Section {
                        ForEach(urgent) { item in
                            row(item)
                        }
                        .onDelete { offsets in store.deleteShopping(offsets.map { urgent[$0] }) }
                    } header: {
                        Label("Urgent · \(urgent.count)", systemImage: "exclamationmark.circle.fill")
                            .font(t.headline(13))
                            .foregroundStyle(urgentColor)
                    }
                    .listRowBackground(urgentColor.opacity(0.12))
                }

                if remaining.isEmpty && inCart.isEmpty && urgent.isEmpty {
                    Text("La liste est vide. Ajoute ce qu'il manque : tout le monde le verra tout de suite.")
                        .font(t.body(16))
                        .foregroundStyle(theme.secondaryText)
                        .listRowBackground(Color.clear)
                }

                Section {
                    ForEach(remaining) { item in
                        row(item)
                    }
                    .onDelete { offsets in store.deleteShopping(offsets.map { remaining[$0] }) }
                }
                .listRowBackground(theme.surface)

                if !inCart.isEmpty {
                    Section {
                        ForEach(inCart) { item in
                            row(item)
                        }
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
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .themedBackground()
            .animation(.snappy, value: store.shopping)
    }

    private var subtitle: String {
        let total = remaining.count + urgent.count
        var text = "\(total) article" + (total > 1 ? "s" : "") + " à prendre"
        if !urgent.isEmpty { text += " · \(urgent.count) urgent" + (urgent.count > 1 ? "s" : "") }
        return text
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Courses").font(t.display(44))
            Text(subtitle)
                .font(t.body(15))
                .foregroundStyle(theme.secondaryText)
                .contentTransition(.numericText())
        }
    }

    private var addField: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus").foregroundStyle(theme.secondaryText)
            TextField("Ajouter un article", text: $newItem)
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
                    .frame(width: 36, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(addUrgent ? "Urgent activé" : "Marquer comme urgent")
            .sensoryFeedback(.selection, trigger: addUrgent)
            if !newItem.isEmpty {
                Button("Ajouter", action: add)
                    .font(t.headline(15))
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
                        store.addShopping(name: name, quantity: nil)
                    } label: {
                        Text(name)
                            .font(t.body(14))
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .overlay(Capsule().strokeBorder(theme.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.trailing, 16)
        }
    }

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
                .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 2) {
                    StrikeText(text: item.name, isStruck: item.isChecked, font: t.body(17), color: theme.text)
                    if let origin = item.origin {
                        Text(origin).font(t.caption(12)).foregroundStyle(theme.secondaryText)
                    }
                }
                Spacer()
                if item.isUrgent && !item.isChecked {
                    Text("URGENT")
                        .font(t.headline(10))
                        .tracking(0.6)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(urgentColor, in: Capsule())
                        .foregroundStyle(.white)
                }
                if let quantity = item.quantity {
                    Text(quantity).font(t.headline(14)).foregroundStyle(theme.secondaryText)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        .contextMenu {
            if !item.isChecked {
                Button(item.isUrgent ? "Retirer l'urgence" : "Marquer comme urgent", systemImage: "exclamationmark.circle") {
                    store.setShoppingUrgent(item, urgent: !item.isUrgent)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: item.isChecked)
    }

    private func add() {
        store.addShopping(name: newItem, quantity: nil, urgent: addUrgent)
        newItem = ""
        addUrgent = false
        addFocused = true
    }
}
