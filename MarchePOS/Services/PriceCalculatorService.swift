import Foundation

enum UrssafPreset: Double, CaseIterable, Identifiable {
    case resale = 12.3
    case craftService = 21.2
    case none = 0.0

    var id: Double { rawValue }

    var localizedTitle: String {
        switch self {
        case .resale: return String(localized: "calc.urssaf.resale")
        case .craftService: return String(localized: "calc.urssaf.craft")
        case .none: return String(localized: "calc.urssaf.none")
        }
    }
}

struct PriceCalculatorInput {
    var materialCost: Double = 0
    var packagingCost: Double = 0
    var minutesToMake: Double = 15
    var targetHourlyRate: Double = 20
    var urssafRatePercent: Double = 12.3
    var cardFeePercent: Double = 1.75
    var sellingPrice: Double = 12
}

enum PriceHealthStatus {
    case loss
    case tight
    case healthy
}

struct PriceAnalysis {
    let directCost: Double
    let laborCost: Double
    let urssafAmount: Double
    let cardFeeAmount: Double
    let netTakeHome: Double
    let netMarginPercent: Double
    let effectiveHourlyRate: Double?
    let breakEvenWithLaborPrice: Double
    let suggestedFairPrice: Double
    let suggestedComfortPrice: Double
    let suggestedPremiumPrice: Double
    let status: PriceHealthStatus
}

enum PriceCalculatorService {

    static func analyze(_ input: PriceCalculatorInput) -> PriceAnalysis {
        let material = max(0, input.materialCost)
        let packaging = max(0, input.packagingCost)
        let directCost = (material + packaging).roundedToCents()

        let minutes = max(0, input.minutesToMake)
        let hourly = max(0, input.targetHourlyRate)
        let laborCost = ((minutes / 60.0) * hourly).roundedToCents()

        let urssafRate = min(max(input.urssafRatePercent, 0), 60) / 100.0
        let cardRate = min(max(input.cardFeePercent, 0), 15) / 100.0
        let totalRate = min(urssafRate + cardRate, 0.85)

        let price = max(0, input.sellingPrice)
        let urssafAmount = (price * urssafRate).roundedToCents()
        let cardFeeAmount = (price * cardRate).roundedToCents()
        let netTakeHome = (price - directCost - urssafAmount - cardFeeAmount).roundedToCents()
        let netMarginPercent = price > 0 ? (netTakeHome / price) * 100.0 : 0
        let effectiveHourlyRate: Double? = minutes > 0 ? (netTakeHome / (minutes / 60.0)).roundedToCents() : nil

        let denominator = max(0.15, 1.0 - totalRate)
        let breakEvenWithLabor = ((directCost + laborCost) / denominator).roundedToCents()

        // Psychological rounding to nearest 0.50 € upwards so makers never underprice
        let fair = roundUpToHalf(max(breakEvenWithLabor, (directCost * 2.2) / denominator))
        let comfort = roundUpToHalf(fair * 1.2)
        let premium = roundUpToHalf(fair * 1.45)

        let status: PriceHealthStatus
        if netTakeHome <= 0 {
            status = .loss
        } else if price + 0.001 < breakEvenWithLabor || netMarginPercent < 35 {
            status = .tight
        } else {
            status = .healthy
        }

        return PriceAnalysis(
            directCost: directCost,
            laborCost: laborCost,
            urssafAmount: urssafAmount,
            cardFeeAmount: cardFeeAmount,
            netTakeHome: netTakeHome,
            netMarginPercent: netMarginPercent,
            effectiveHourlyRate: effectiveHourlyRate,
            breakEvenWithLaborPrice: breakEvenWithLabor,
            suggestedFairPrice: fair,
            suggestedComfortPrice: comfort,
            suggestedPremiumPrice: premium,
            status: status
        )
    }

    static func roundUpToHalf(_ value: Double) -> Double {
        guard value > 0 else { return 0.5 }
        return (ceil(value * 2.0) / 2.0).roundedToCents()
    }
}
