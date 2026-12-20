//
//  AddEditPayableSheet+Helpers.swift
//  Payables
//

import SwiftUI
import SwiftData

extension AddEditPayableSheet {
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

    var priceChangeFooterText: String {
        switch priceChangeMode {
        case .nextCycle:
            return "Records the previous price in history and applies the new price starting \(previewNextDueDate.formatted(date: .abbreviated, time: .omitted))."
        case .currentCycle:
            return "Records the previous price in history and applies the new price from today."
        case .customDate:
            return "Applies the new price starting \(customEffectiveDate.formatted(date: .abbreviated, time: .omitted))."
        case .allPayments:
            return "Updates the price across all past and future cycles without adding a price-change history entry."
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

    func validateAndSave() {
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

        let effectiveEndDate: Date? = (isRecurring && hasEndDate) ? endDate : nil
        if let end = effectiveEndDate,
           Calendar.current.startOfDay(for: end) < Calendar.current.startOfDay(for: startDate) {
            dateError = "End date cannot be before the start date."
        }

        guard titleError == nil, amountError == nil, websiteError == nil, dateError == nil,
              let finalAmount = validAmount else {
            return
        }

        let trimmedPlan = planDetails.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)

        let savedPayable: Payable
        if let payable = payableToEdit {
            // Record price history if editing a recurring payable's price/currency
            if showPriceChangeOptions && priceChangeMode != .allPayments {
                var history = payable.priceHistory
                if history.isEmpty {
                    history.append(
                        PayablePriceHistoryEntry(
                            effectiveDate: payable.startDate,
                            amount: payable.amount,
                            currencyCode: payable.currencyCode
                        )
                    )
                }
                let effectiveDate: Date
                switch priceChangeMode {
                case .nextCycle: effectiveDate = previewNextDueDate
                case .currentCycle: effectiveDate = Date()
                case .customDate: effectiveDate = customEffectiveDate
                case .allPayments: effectiveDate = startDate
                }
                history.append(
                    PayablePriceHistoryEntry(
                        effectiveDate: effectiveDate,
                        amount: finalAmount,
                        currencyCode: currencyCode
                    )
                )
                payable.priceHistory = history
            }

            payable.title = trimmedTitle
            payable.planDetails = trimmedPlan
            payable.amount = finalAmount
            payable.currencyCode = currencyCode
            payable.billingCycle = billingCycle
            payable.startDate = startDate
            payable.endDate = effectiveEndDate
            payable.isRecurring = isRecurring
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
            payable.nextDueDate = isRecurring ? billingCycle.calculateNextDueDate(from: startDate) : startDate
            savedPayable = payable
        } else {
            let newPayable = Payable(
                title: trimmedTitle,
                planDetails: trimmedPlan,
                amount: finalAmount,
                currencyCode: currencyCode,
                billingCycle: billingCycle,
                startDate: startDate,
                endDate: effectiveEndDate,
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
