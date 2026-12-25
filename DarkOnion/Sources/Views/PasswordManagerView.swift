import SwiftUI

struct PasswordManagerView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var manager = PasswordManagerService.shared
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    @State private var editingCredential: SavedCredential?
    @State private var showEditor = false
    @State private var revealedIDs: Set<UUID> = []

    private var bg: Color { ThemePalette.background(mode: settings.themeMode) }
    private var rowBg: Color { ThemePalette.surface(mode: settings.themeMode) }
    private var textPrimary: Color { ThemePalette.primaryText(highContrast: settings.highContrastText) }
    private var textSecondary: Color { ThemePalette.secondaryText(highContrast: settings.highContrastText) }

    private var filtered: [SavedCredential] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return manager.credentials }
        return manager.credentials.filter {
            $0.normalizedDomain.contains(q) || $0.username.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if !manager.isUnlocked {
                    lockView
                } else {
                    unlockedList
                }
            }
            .background(bg.ignoresSafeArea())
            .navigationTitle(L10n.t("Пароли", "Passwords"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if manager.isUnlocked {
                        Button {
                            editingCredential = nil
                            showEditor = true
                        } label: {
                            Image(systemName: "plus")
                                .fontWeight(.semibold)
                                .foregroundStyle(textPrimary)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Готово", "Done")) {
                        manager.lock()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(textPrimary)
                }
            }
            .sheet(isPresented: $showEditor) {
                PasswordEditorSheet(settings: settings, existing: editingCredential) { saved in
                    manager.addOrUpdate(saved)
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
        .onAppear {
            if !manager.isUnlocked {
                Task { _ = await manager.unlock() }
            }
        }
        .onDisappear {
            revealedIDs.removeAll()
            manager.lock()
        }
    }

    private var lockView: some View {
        VStack(spacing: 18) {
            Spacer()
            TelegramSquircleIcon(symbol: "key.fill", colors: [Color(hex: "0A84FF")], size: 58)
            VStack(spacing: 6) {
                Text(L10n.t("Пароли защищены", "Passwords Locked"))
                    .font(ThemePalette.uiFont(21, weight: .bold))
                    .foregroundStyle(textPrimary)
                Text(L10n.t("Шифрование AES-256-GCM + Keychain.\nДля доступа требуется Face ID или код-пароль.", "AES-256-GCM + Keychain encrypted.\nUnlock with Face ID or passcode."))
                    .font(ThemePalette.uiFont(13))
                    .foregroundStyle(textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            if let err = manager.lastError {
                Text(err)
                    .font(ThemePalette.uiFont(12))
                    .foregroundStyle(ThemePalette.danger)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }
            Button {
                Task { _ = await manager.unlock() }
            } label: {
                Label(L10n.t("Разблокировать", "Unlock"), systemImage: "faceid")
                    .font(ThemePalette.uiFont(15.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color(hex: "0A84FF")))
            }
            .buttonStyle(LiquidPressStyle())
            Spacer()
        }
    }

    private var unlockedList: some View {
        let report = manager.auditReport
        return List {
            // Google Chrome-style Password Checkup card
            Section {
                HStack(spacing: 12) {
                    TelegramSquircleIcon(
                        symbol: report.totalIssues == 0 ? "checkmark.shield.fill" : "exclamationmark.triangle.fill",
                        colors: [report.totalIssues == 0 ? Color(hex: "30B866") : Color(hex: "FF9500")],
                        size: 32
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("Проверка безопасности", "Password Checkup"))
                            .font(ThemePalette.uiFont(14.5, weight: .semibold))
                            .foregroundStyle(textPrimary)
                        Text(report.totalIssues == 0
                             ? L10n.t("Все пароли надёжны и уникальны", "All passwords look strong & unique")
                             : L10n.t("Слабых: \(report.weakIDs.count) • Повторяющихся: \(report.reusedIDs.count)", "Weak: \(report.weakIDs.count) • Reused: \(report.reusedIDs.count)"))
                            .font(ThemePalette.uiFont(12))
                            .foregroundStyle(report.totalIssues == 0 ? ThemePalette.online : ThemePalette.warning)
                    }
                    Spacer()
                }
                .padding(.vertical, 3)
                .listRowBackground(rowBg)
            }

            if filtered.isEmpty {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "key")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(textSecondary)
                        Text(L10n.t("Нет сохранённых паролей", "No saved passwords"))
                            .font(ThemePalette.uiFont(14))
                            .foregroundStyle(textSecondary)
                        Button(L10n.t("Добавить пароль", "Add Password")) {
                            editingCredential = nil
                            showEditor = true
                        }
                        .font(ThemePalette.uiFont(14, weight: .semibold))
                        .foregroundStyle(Color(hex: "0A84FF"))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .listRowBackground(rowBg)
                }
            } else {
                Section(L10n.t("СОХРАНЁННЫЕ (\(filtered.count))", "SAVED (\(filtered.count))")) {
                    ForEach(filtered) { cred in
                        credentialRow(cred, report: report)
                            .listRowBackground(rowBg)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    manager.delete(cred)
                                } label: {
                                    Label(L10n.t("Удалить", "Delete"), systemImage: "trash")
                                }
                            }
                    }
                }
            }

            Section {
                Toggle(L10n.t("Предлагать сохранять пароли", "Offer to save passwords"), isOn: $settings.offerSavePasswords)
                    .listRowBackground(rowBg)
                Text(L10n.t("Скопированные пароли автоматически стираются из буфера через 30 секунд и не отправляются на другие устройства.", "Copied passwords auto-clear from clipboard after 30s and stay local to this iPhone."))
                    .font(ThemePalette.uiFont(11.5))
                    .foregroundStyle(textSecondary)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .searchable(text: $searchText, prompt: L10n.t("Поиск по сайту или логину", "Search site or username"))
    }

    private func credentialRow(_ cred: SavedCredential, report: PasswordAuditReport) -> some View {
        let revealed = revealedIDs.contains(cred.id)
        let hasIssue = report.weakIDs.contains(cred.id) || report.reusedIDs.contains(cred.id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(cred.normalizedDomain)
                            .font(ThemePalette.uiFont(15, weight: .semibold))
                            .foregroundStyle(textPrimary)
                        if hasIssue {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(ThemePalette.warning)
                        }
                    }
                    Text(cred.username)
                        .font(ThemePalette.uiFont(12.5))
                        .foregroundStyle(textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    if revealed { revealedIDs.remove(cred.id) }
                    else { revealedIDs.insert(cred.id) }
                    Haptics.selection()
                } label: {
                    Image(systemName: revealed ? "eye.slash" : "eye")
                        .font(.system(size: 15))
                        .foregroundStyle(textSecondary)
                }
                .buttonStyle(.plain)
                Button {
                    editingCredential = cred
                    showEditor = true
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 15))
                        .foregroundStyle(textSecondary)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                Text(revealed ? cred.password : String(repeating: "•", count: min(14, max(8, cred.password.count))))
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(revealed ? textPrimary : textSecondary)
                    .lineLimit(1)
                Spacer()
                Button(L10n.t("Логин", "User")) {
                    ClipboardGuard.copySensitive(cred.username, expiresIn: 30)
                    BrowserStore.shared.showToast(L10n.t("Логин скопирован (30с)", "Username copied (30s)"), symbol: "doc.on.doc", style: .info)
                }
                .font(ThemePalette.uiFont(11.5, weight: .medium))
                .foregroundStyle(Color(hex: "0A84FF"))
                .buttonStyle(.plain)
                Button(L10n.t("Пароль", "Pass")) {
                    ClipboardGuard.copySensitive(cred.password, expiresIn: 30)
                    BrowserStore.shared.showToast(L10n.t("Пароль скопирован (30с)", "Password copied (30s)"), symbol: "key.fill", style: .success)
                }
                .font(ThemePalette.uiFont(11.5, weight: .semibold))
                .foregroundStyle(ThemePalette.online)
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct PasswordEditorSheet: View {
    @ObservedObject var settings: AppSettings
    let existing: SavedCredential?
    let onSave: (SavedCredential) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var domain = ""
    @State private var username = ""
    @State private var password = ""
    @State private var notes = ""
    @State private var genLength: Double = 20
    @State private var includeSymbols = true

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.t("ДАННЫЕ ВХОДА", "LOGIN")) {
                    TextField(L10n.t("Сайт (например, example.org)", "Site (e.g. example.org)"), text: $domain)
                        .keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                    TextField(L10n.t("Логин / Email", "Username / Email"), text: $username)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                    TextField(L10n.t("Пароль", "Password"), text: $password)
                        .font(.system(size: 14, design: .monospaced))
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                }
                Section(L10n.t("ГЕНЕРАТОР ПАРОЛЕЙ", "PASSWORD GENERATOR")) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L10n.t("Длина", "Length"))
                            Spacer()
                            Text("\(Int(genLength))").font(.system(size: 13.5, design: .monospaced)).foregroundStyle(ThemePalette.online)
                        }
                        Slider(value: $genLength, in: 12...32, step: 1)
                    }.listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                    Toggle(L10n.t("Спецсимволы (!@#$%)", "Symbols (!@#$%)"), isOn: $includeSymbols)
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                    Button {
                        password = PasswordManagerService.generateStrongPassword(length: Int(genLength), includeSymbols: includeSymbols)
                        Haptics.selection()
                    } label: {
                        Label(L10n.t("Сгенерировать надёжный пароль", "Generate Strong Password"), systemImage: "wand.and.stars")
                            .foregroundStyle(Color(hex: "0A84FF"))
                    }.listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                }
                Section(L10n.t("ЗАМЕТКА", "NOTES")) {
                    TextField(L10n.t("Необязательно", "Optional"), text: $notes)
                        .listRowBackground(ThemePalette.surface(mode: settings.themeMode))
                }
            }
            .scrollContentBackground(.hidden)
            .background(ThemePalette.background(mode: settings.themeMode).ignoresSafeArea())
            .navigationTitle(existing == nil ? L10n.t("Новый пароль", "New Password") : L10n.t("Изменить", "Edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.t("Отмена", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Сохранить", "Save")) {
                        let item = SavedCredential(
                            id: existing?.id ?? UUID(),
                            domain: domain,
                            username: username,
                            password: password,
                            notes: notes
                        )
                        onSave(item)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(domain.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)
                }
            }
            .onAppear {
                if let existing {
                    domain = existing.domain
                    username = existing.username
                    password = existing.password
                    notes = existing.notes
                } else {
                    password = PasswordManagerService.generateStrongPassword(length: 20, includeSymbols: true)
                }
            }
        }
        .preferredColorScheme(ThemePalette.colorScheme)
    }
}
