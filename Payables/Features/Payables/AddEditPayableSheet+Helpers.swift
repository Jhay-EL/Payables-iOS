//
//  AddEditPayableSheet+Helpers.swift
//  Payables
//

import SwiftUI
import SwiftData

extension AddEditPayableSheet {
    // MARK: - Auto Brand Logo Matching (Apple Intelligence + Configured Provider)

    func scheduleAutoBrandLogoLookup(for rawTitle: String) {
        guard !isEditing, !hasManuallyCustomizedIcon else { return }

        autoBrandLookupTask?.cancel()
        autoBrandLookupTask = nil

        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            revertAutoAppliedBrandIfNeeded()
            autoBrandMatchStatus = .idle
            return
        }

        if TheSVGCatalogService.isGenericPersonalBillTitle(trimmed) {
            revertAutoAppliedBrandIfNeeded()
            autoBrandMatchStatus = .notFound
            return
        }

        let providerSnapshot = activeBrandGenerator
        let websiteSnapshot = websiteURLString

        autoBrandLookupTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            guard !isEditing, !hasManuallyCustomizedIcon else { return }
            guard title.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed else { return }

            withAnimation(.easeInOut(duration: 0.18)) {
                autoBrandMatchStatus = .searching
            }

            let result = await AutoBrandLogoResolver.resolve(
                query: trimmed,
                website: websiteSnapshot,
                preferredProvider: providerSnapshot
            )

            guard !Task.isCancelled else { return }
            guard !isEditing, !hasManuallyCustomizedIcon else { return }
            guard title.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed else { return }

            if let result {
                withAnimation(.easeInOut(duration: 0.22)) {
                    customIconFileName = result.fileName
                    lastAutoAppliedIconFileName = result.fileName
                    brandColorHexes = result.brandColorHexes
                    if !hasManuallyCustomizedColor, let firstHex = result.brandColorHexes.first {
                        selectedColorHex = firstHex
                        customColor = Color(hex: firstHex)
                    }
                    autoBrandMatchStatus = .matched(
                        providerName: result.provider.displayName,
                        usedAI: result.usedAppleIntelligence
                    )
                }
            } else {
                revertAutoAppliedBrandIfNeeded()
                withAnimation(.easeInOut(duration: 0.18)) {
                    autoBrandMatchStatus = .notFound
                }
            }
        }
    }

    func revertAutoAppliedBrandIfNeeded() {
        guard let lastAuto = lastAutoAppliedIconFileName,
              customIconFileName == lastAuto else {
            return
        }
        withAnimation(.easeInOut(duration: 0.18)) {
            customIconFileName = nil
            lastAutoAppliedIconFileName = nil
            brandColorHexes = []
            if !hasManuallyCustomizedColor {
                selectedColorHex = initialColorHex
                customColor = Color(hex: initialColorHex)
            }
        }
    }

    // MARK: - Helpers

    func paymentMethodBadgeColors(for method: PaymentMethod?) -> (foreground: Color, background: Color) {
        guard let method else {
            return (.secondary, Color.secondary.opacity(0.15))
        }
        let baseColor = method.color
        let isAppleLogo = method.iconName == "apple.logo"
        let isTooDarkInDarkMode = colorScheme == .dark && baseColor.relativeLuminance < 0.045
        let isTooLightInLightMode = colorScheme == .light && baseColor.relativeLuminance > 0.86

        if isAppleLogo || isTooDarkInDarkMode || isTooLightInLightMode {
            return (
                foreground: .primary,
                background: Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08)
            )
        }
        return (baseColor, baseColor.opacity(0.15))
    }

    func openCategoryManager() {
        focusedField = nil
        categoryIDsBeforeManage = Set(categories.map(\.id))
        showingCategoryManager = true
    }

    func openPaymentMethodManager() {
        focusedField = nil
        paymentMethodIDsBeforeManage = Set(paymentMethods.map(\.id))
        showingPaymentMethodManager = true
    }

    func syncSelectionAfterCategoryManage() {
        if let current = selectedCategory, !categories.contains(where: { $0.id == current.id }) {
            selectedCategory = nil
        }
        if let newlyAdded = categories.first(where: { !categoryIDsBeforeManage.contains($0.id) }) {
            selectedCategory = newlyAdded
        }
    }

    func syncSelectionAfterPaymentMethodManage() {
        if let current = selectedPaymentMethod, !paymentMethods.contains(where: { $0.id == current.id }) {
            selectedPaymentMethod = nil
        }
        if let newlyAdded = paymentMethods
            .filter({ !paymentMethodIDsBeforeManage.contains($0.id) })
            .max(by: { $0.createdAt < $1.createdAt }) {
            selectedPaymentMethod = newlyAdded
        }
    }

    static func buildPriceChangeOptions(
        startDate: Date,
        billingCycle: BillingCycle,
        isRecurring: Bool,
        endDate: Date?,
        paidThroughDate: Date?,
        customEffectiveDate: Date,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> [PriceChangeEffectiveOption] {
        let todayDay = calendar.startOfDay(for: today)
        let startDay = calendar.startOfDay(for: startDate)
        guard isRecurring, startDay <= todayDay else { return [] }

        let endDay = endDate.map { calendar.startOfDay(for: $0) }
        let nextCycleDate = Payable.resolveDisplayDueDate(
            startDate: startDate,
            cycle: billingCycle,
            isRecurring: true,
            endDate: endDate,
            today: today,
            paidThroughDate: paidThroughDate,
            calendar: calendar
        )
        let nextCycleDay = calendar.startOfDay(for: nextCycleDate)
        let latestCycleDate = Payable.latestCycleDateOnOrBefore(
            startDate: startDate,
            cycle: billingCycle,
            isRecurring: true,
            endDate: endDate,
            today: today,
            calendar: calendar
        )
        let clampedCustomDate = Payable.clampEffectiveDate(
            customEffectiveDate,
            startDate: startDate,
            endDate: endDate,
            calendar: calendar
        )

        var options: [PriceChangeEffectiveOption] = []

        if nextCycleDay > todayDay {
            options.append(
                PriceChangeEffectiveOption(
                    mode: .nextCycle,
                    title: "From next payment",
                    subtitle: nextCycleDate.formatted(date: .long, time: .omitted),
                    effectiveDate: nextCycleDate
                )
            )
            if let cycleDate = latestCycleDate {
                options.append(
                    PriceChangeEffectiveOption(
                        mode: .currentCycle,
                        title: "From current cycle",
                        subtitle: cycleDate.formatted(date: .long, time: .omitted),
                        effectiveDate: cycleDate
                    )
                )
            }
        } else if nextCycleDay == todayDay {
            options.append(
                PriceChangeEffectiveOption(
                    mode: .currentCycle,
                    title: "From today's payment",
                    subtitle: todayDay.formatted(date: .long, time: .omitted),
                    effectiveDate: todayDay
                )
            )
            let followingCycle = billingCycle.advance(date: todayDay, calendar: calendar)
            let followingDay = calendar.startOfDay(for: followingCycle)
            if endDay == nil || followingDay <= endDay! {
                options.append(
                    PriceChangeEffectiveOption(
                        mode: .nextCycle,
                        title: "From next payment",
                        subtitle: followingCycle.formatted(date: .long, time: .omitted),
                        effectiveDate: followingCycle
                    )
                )
            }
        } else {
            if let cycleDate = latestCycleDate {
                options.append(
                    PriceChangeEffectiveOption(
                        mode: .currentCycle,
                        title: "From latest payment",
                        subtitle: cycleDate.formatted(date: .long, time: .omitted),
                        effectiveDate: cycleDate
                    )
                )
            }
        }

        options.append(
            PriceChangeEffectiveOption(
                mode: .customDate,
                title: "From custom date",
                subtitle: clampedCustomDate.formatted(date: .long, time: .omitted),
                effectiveDate: clampedCustomDate
            )
        )
        options.append(
            PriceChangeEffectiveOption(
                mode: .allPayments,
                title: "All payments (fix typo)",
                subtitle: "Updates past and future payments",
                effectiveDate: nil
            )
        )

        return options
    }

    @ViewBuilder
    var customEffectiveDatePicker: some View {
        let startDay = Calendar.current.startOfDay(for: startDate)
        if let end = effectiveEndDate, Calendar.current.startOfDay(for: end) >= startDay {
            DatePicker(
                "Effective Date",
                selection: $customEffectiveDate,
                in: startDay...Calendar.current.startOfDay(for: end),
                displayedComponents: .date
            )
        } else {
            DatePicker(
                "Effective Date",
                selection: $customEffectiveDate,
                in: startDay...,
                displayedComponents: .date
            )
        }
    }

    @ViewBuilder
    var applyPriceChangePopupSheet: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Text("Apply Price Change")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            applyPriceChangeFormContent
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)

            Divider()

            HStack(spacing: 10) {
                Spacer()

                Button("Cancel") {
                    showingPriceChangePopup = false
                }
                .buttonStyle(.bordered)
                .tint(.primary)
                .keyboardShortcut(.cancelAction)

                Button("Apply") {
                    if userSelectedPriceChangeMode == nil {
                        userSelectedPriceChangeMode = selectedPriceChangeOption?.mode
                    }
                    showingPriceChangePopup = false
                    validateAndSave(skipPriceChangePrompt: true)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .background(AppCanvasBackdropView())
        .macOSSheetFrame(minWidth: 420, idealWidth: 460, minHeight: 380, idealHeight: 440)
        #else
        NavigationStack {
            applyPriceChangeFormContent
                .nativeGroupedFormStyle()
                .navigationTitle("Apply Price Change")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            showingPriceChangePopup = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Apply") {
                            if userSelectedPriceChangeMode == nil {
                                userSelectedPriceChangeMode = selectedPriceChangeOption?.mode
                            }
                            showingPriceChangePopup = false
                            validateAndSave(skipPriceChangePrompt: true)
                        }
                        .fontWeight(.semibold)
                        #if !os(visionOS)
                        .buttonStyle(.glassProminent)
                        #endif
                    }
                }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #endif
        #endif
    }

    private var applyPriceChangeFormContent: some View {
        Form {
            if let existing = payableToEdit {
                Section {
                    HStack(spacing: 10) {
                        Text(existing.amount.formatted(.currency(code: existing.currencyCode)))
                            .appAmountFont(.headline, weight: .semibold)
                            .foregroundStyle(.secondary)
                            .strikethrough()

                        Image(systemName: "arrow.right")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(.tertiary)

                        Text(parsedAmount.formatted(.currency(code: currencyCode)))
                            .appAmountFont(.headline, weight: .bold)
                            .foregroundStyle(Color.accentColor)

                        Spacer()
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text("Price Update")
                }
            }

            Section {
                ForEach(priceChangeOptions) { option in
                    let isSelected = activeSelectedPriceChangeMode == option.mode
                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            userSelectedPriceChangeMode = option.mode
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.5))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title)
                                    .font(isSelected ? .body.weight(.semibold) : .body)
                                    .foregroundStyle(.primary)

                                Text(option.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer(minLength: 8)
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if activeSelectedPriceChangeMode == .customDate {
                    customEffectiveDatePicker
                }
            } header: {
                Text("When should the new price take effect?")
            } footer: {
                Text(priceChangeFooterText)
            }
        }
    }

    var priceChangeFooterText: String {
        guard let selected = selectedPriceChangeOption else {
            return "Choose when the updated price should apply."
        }
        switch selected.mode {
        case .nextCycle:
            if let date = selected.effectiveDate {
                return "Keeps past payments unchanged and applies the new price starting \(date.formatted(date: .abbreviated, time: .omitted))."
            }
            return "Keeps past payments unchanged and applies the new price on the next payment."
        case .currentCycle:
            if let date = selected.effectiveDate {
                return "Preserves earlier cycles in history and applies the new price from \(date.formatted(date: .abbreviated, time: .omitted))."
            }
            return "Preserves earlier cycles in history and applies the new price from the current cycle."
        case .customDate:
            let clamped = Payable.clampEffectiveDate(customEffectiveDate, startDate: startDate, endDate: effectiveEndDate)
            return "Preserves payments before \(clamped.formatted(date: .abbreviated, time: .omitted)) and applies the new price from that date onward."
        case .allPayments:
            return "Updates all past and future payments to the new price and clears prior price history."
        }
    }

    func parseDecimalAmount(_ text: String) -> Decimal? {
        let cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty else { return nil }
        return Decimal(string: cleaned)
    }

    func normalizedWebsiteURL(_ raw: String) -> (valid: Bool, normalized: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (true, "") }

        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: candidate),
              let host = url.host,
              host.contains(".") else {
            return (false, trimmed)
        }
        return (true, candidate)
    }

    func populateInitialState() {
        if let payable = payableToEdit {
            title = payable.title
            amountString = "\(payable.amount)"
            planDetails = payable.planDetails
            currencyCode = payable.currencyCode
            isRecurring = payable.isRecurring
            billingCycle = payable.billingCycle
            startDate = payable.startDate
            if let end = payable.endDate {
                hasEndDate = true
                endDate = end
            } else {
                hasEndDate = false
            }
            selectedCategory = payable.category
            selectedPaymentMethod = payable.paymentMethod
            selectedIcon = payable.iconName
            customIconFileName = payable.customIconFileName
            brandColorHexes = payable.brandColorHexes
            selectedColorHex = payable.hexColor
            customColor = Color(hex: payable.hexColor)
            websiteURLString = payable.websiteURLString
            notes = payable.notes
            customEffectiveDate = Payable.clampEffectiveDate(
                Date(),
                startDate: payable.startDate,
                endDate: payable.isRecurring ? payable.endDate : nil
            )
            userSelectedPriceChangeMode = nil
        } else {
            currencyCode = defaultCurrency
            selectedCategory = initialCategory ?? categories.first
            selectedPaymentMethod = paymentMethods.first
            customColor = Color(hex: selectedColorHex)
        }

        // Capture initial snapshot
        initialTitle = title
        initialAmountString = amountString
        initialPlanDetails = planDetails
        initialCurrencyCode = currencyCode
        initialIsRecurring = isRecurring
        initialBillingCycle = billingCycle
        initialStartDate = startDate
        initialHasEndDate = hasEndDate
        initialEndDate = endDate
        initialCategoryID = selectedCategory?.id
        initialPaymentMethodID = selectedPaymentMethod?.id
        initialIcon = selectedIcon
        initialCustomIconFileName = customIconFileName
        initialColorHex = selectedColorHex
        initialWebsite = websiteURLString
        initialNotes = notes
    }

    func validateAndSave(skipPriceChangePrompt: Bool = false) {
        titleError = nil
        amountError = nil
        websiteError = nil
        dateError = nil

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedTitle.isEmpty {
            titleError = "Please enter a name for this payable."
        }

        let validAmount = parseDecimalAmount(amountString)
        if validAmount == nil || (validAmount ?? 0) <= 0 {
            amountError = "Please enter a valid amount greater than 0."
        }

        let websiteCheck = normalizedWebsiteURL(websiteURLString)
        if !websiteCheck.valid {
            websiteError = "Please enter a valid website URL (e.g. netflix.com)."
        }

        let endDateToPersist: Date? = effectiveEndDate
        if let end = endDateToPersist,
           Calendar.current.startOfDay(for: end) < Calendar.current.startOfDay(for: startDate) {
            dateError = "End date cannot be before the start date."
        }

        guard titleError == nil, amountError == nil, websiteError == nil, dateError == nil,
              let finalAmount = validAmount else {
            return
        }

        // If the user changed the price/currency of an existing recurring payable with past payments
        // and hasn't explicitly chosen an Apply Price Change option yet, present the popup so they can choose.
        if !skipPriceChangePrompt && showPriceChangeOptions && !priceChangeOptions.isEmpty && userSelectedPriceChangeMode == nil {
            showingPriceChangePopup = true
            return
        }

        let trimmedPlan = planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)

        let savedPayable: Payable
        if let payable = payableToEdit {
            let updatedPriceHistory = Payable.resolveUpdatedPriceHistoryOnSave(
                isRecurring: isRecurring,
                oldStartDate: payable.startDate,
                newStartDate: startDate,
                oldAmount: payable.amount,
                oldCurrencyCode: payable.currencyCode,
                existingPriceHistory: payable.priceHistory,
                newAmount: finalAmount,
                newCurrencyCode: currencyCode,
                applyPriceChangeOption: showPriceChangeOptions,
                effectiveDate: selectedPriceChangeOption?.effectiveDate,
                endDate: endDateToPersist
            )

            let nextPaidThrough = preservedPaidThroughDate

            payable.title = trimmedTitle
            payable.planDetails = trimmedPlan
            payable.amount = finalAmount
            payable.currencyCode = currencyCode
            payable.billingCycle = billingCycle
            payable.startDate = startDate
            payable.endDate = endDateToPersist
            payable.paidThroughDate = nextPaidThrough
            payable.isRecurring = isRecurring
            payable.priceHistory = updatedPriceHistory
            payable.category = selectedCategory
            payable.paymentMethod = selectedPaymentMethod
            payable.iconName = selectedIcon
            payable.customIconFileName = customIconFileName
            payable.customIconData = CustomIconsStore.shared.loadPNGData(fileName: customIconFileName)
            payable.brandColorHexes = brandColorHexes
            payable.hexColor = selectedColorHex
            payable.websiteURLString = websiteCheck.normalized
            payable.notes = trimmedNotes
            payable.updatedAt = Date()
            payable.nextDueDate = Payable.resolveDisplayDueDate(
                startDate: startDate,
                cycle: billingCycle,
                isRecurring: isRecurring,
                endDate: endDateToPersist,
                paidThroughDate: nextPaidThrough
            )
            savedPayable = payable
        } else {
            let newPayable = Payable(
                title: trimmedTitle,
                planDetails: trimmedPlan,
                amount: finalAmount,
                currencyCode: currencyCode,
                billingCycle: billingCycle,
                startDate: startDate,
                endDate: endDateToPersist,
                isRecurring: isRecurring,
                notes: trimmedNotes,
                websiteURLString: websiteCheck.normalized,
                iconName: selectedIcon,
                customIconFileName: customIconFileName,
                brandColorsCSV: brandColorHexes.isEmpty ? nil : brandColorHexes.joined(separator: ","),
                hexColor: selectedColorHex,
                category: selectedCategory,
                paymentMethod: selectedPaymentMethod,
                createdAt: Date(),
                updatedAt: Date()
            )
            modelContext.insert(newPayable)
            savedPayable = newPayable
        }

        if notificationsEnabled && savedPayable.isActive {
            NotificationManager.shared.scheduleNotification(for: savedPayable, daysBefore: reminderDaysBefore)
        } else {
            NotificationManager.shared.cancelNotification(for: savedPayable)
        }

        try? modelContext.save()
        dismiss()
    }
}
