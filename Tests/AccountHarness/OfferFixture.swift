#if ONBOARDING_TESTS && NEXTBUBBLE_REVENUECAT && targetEnvironment(simulator)
// Appended to the temporary copy so fileprivate offer identities stay inaccessible in the app.
extension RevenueCatSandbox {
    private static var fixtureTrialExpired = false
    func fixtureOffers(_ session: LiveSession) -> [Offer] {
        let eligibility = ProcessInfo.processInfo.environment["FIXTURE_ELIGIBILITY"]
        let generation = UUID()
        func offer(_ plan: Offer.Plan) -> Offer {
            let yearly = plan == .annual
            let trial = !Self.fixtureTrialExpired && (eligibility == "both" || (yearly && eligibility == "eligible"))
            return Offer(daily: session.account.plus, plan: plan, sku: yearly ? "test.year" : "test.month",
                         localizedPrice: yearly ? "39,99 €" : "4,99 €", localizedPeriod: yearly ? "1 year" : "1 month",
                         trialDuration: trial ? "1 week" : nil,
                         generation: generation, offeringID: "test", packageID: yearly ? "annual" : "monthly",
                         groupID: "fictional", price: yearly ? 39.99 : 4.99, currency: "EUR",
                         trialPeriod: trial ? DateComponents(day: 7) : nil,
                         trialPrice: trial ? "0,00 €" : nil)
        }
        return eligibility == "unknown" ? [offer(.monthly)] : [offer(.monthly), offer(.annual)]
    }
}
#endif
