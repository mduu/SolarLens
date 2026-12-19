import SwiftUI

struct GridScreen: View {
    @Environment(CurrentBuildingState.self) var model: CurrentBuildingState
    @State var isLoading = false
    @State var energyManager: EnergyManager = SolarManager.shared
    @State var statisticsOverview: StatisticsOverview? = nil
    @State var lastStatisticsUpdate: Date? = nil
    @State private var importCost: Double?
    @State private var exportRevenue: Double?

    var body: some View {
        ZStack {

            LinearGradient(
                gradient: Gradient(colors: [
                    .indigo.opacity(0.4), .indigo.opacity(0.1),
                ]),
                startPoint: .top,
                endPoint: .bottom
            )
            .edgesIgnoringSafeArea(.all)

            GeometryReader { geometry in
                let isSmallScreen = geometry.size.width < 180

                ScrollView {

                    VStack(alignment: .leading) {

                        GridToday(
                            importToday: model.overviewData.todayGridImported ?? 0,
                            exportToday: model.overviewData.todayGridExported,
                            importCost: importCost,
                            exportRevenue: exportRevenue
                        )

                        HStack {
                            EfficiencyInfoView(
                                todaySelfConsumptionRate: model
                                    .overviewData
                                    .todaySelfConsumptionRate,
                                todayAutarchyDegree: model
                                    .overviewData
                                    .todayAutarchyDegree,
                                showLegend: true,
                                showTitle: false,
                                legendAtBottom: false
                            )
                            .frame(maxHeight: 47)

                            Spacer()
                        }
                        .padding(.top, 14)

                        if statisticsOverview != nil {

                            VStack {

                                SelfConsumption(
                                    weekStatistics: statisticsOverview!.week,
                                    monthStatistics: statisticsOverview!.month,
                                    yearStatistics: statisticsOverview!.year,
                                    overallStatistics: statisticsOverview!.overall,
                                    isSmall: isSmallScreen
                                )
                                .padding(.top, 22)

                                AutarkyDetails(
                                    weekStatistics: statisticsOverview!.week,
                                    monthStatistics: statisticsOverview!.month,
                                    yearStatistics: statisticsOverview!.year,
                                    overallStatistics: statisticsOverview!.overall,
                                    isSmall: isSmallScreen
                                )
                                .padding(.top, 11)
                            }

                        }  // :VStack
                    }

                }  // :ScrollView

            }  // :GeometryReader
            .padding(.horizontal)

            if isLoading {
                ProgressView()
                    .tint(.orange)
                    .padding()
                    .foregroundStyle(.orange)
                    .background(Color.black.opacity(0.7))
            }

        }  // :ZStack
        .onAppear {
            Task {
                isLoading = true
                await fetchData()
                isLoading = false
            }
        }
    }

    func fetchData() async {
        let fifteenMinutesAgo = Date().addingTimeInterval(-15 * 60)

        if lastStatisticsUpdate == nil || lastStatisticsUpdate! < fifteenMinutesAgo {
            async let statsTask = try? energyManager.fetchStatisticsOverview()
            async let mainDataTask = try? energyManager.fetchMainData(
                from: Date.todayStartOfDay(), to: Date.todayEndOfDay())
            async let tariffTask = try? energyManager.fetchTariff()
            async let tariffSettingsTask = try? energyManager.fetchDetailedTariffs()

            let (stats, mainData, tariff, tariffSettings) = await (
                statsTask, mainDataTask, tariffTask, tariffSettingsTask)

            statisticsOverview = stats
            lastStatisticsUpdate = Date()

            if let data = mainData?.data {
                importCost = TariffCalculator.gridImportCost(
                    data: data, tariffSettings: tariffSettings, fallbackTariff: tariff)
                exportRevenue = TariffCalculator.gridExportRevenue(
                    data: data, tariffSettings: tariffSettings, fallbackTariff: tariff)
            }
        }
    }
}

#Preview("Sunny day") {
    let dayConsumption = 19876.3
    let dayProduction = 42309.2
    let daySelfConsumption = 42309.2
    let selfCunsumptionRate = 100 / dayProduction * dayConsumption
    let autantchyDegree = 100.0

    let statistics = StatisticsOverview(
        week: Statistics(
            consumption: dayConsumption * 7,
            production: dayProduction * 7,
            selfConsumption: daySelfConsumption * 7,
            selfConsumptionRate: selfCunsumptionRate,
            autarchyDegree: autantchyDegree,
        ),
        month: Statistics(
            consumption: dayConsumption * 30,
            production: dayProduction * 30,
            selfConsumption: daySelfConsumption * 30,
            selfConsumptionRate: selfCunsumptionRate,
            autarchyDegree: autantchyDegree,
        ),
        year: Statistics(
            consumption: dayConsumption * 365,
            production: dayProduction * 365,
            selfConsumption: daySelfConsumption * 365,
            selfConsumptionRate: selfCunsumptionRate,
            autarchyDegree: autantchyDegree,
        ),
        overall: Statistics(
            consumption: dayConsumption * 600,
            production: dayProduction * 600,
            selfConsumption: daySelfConsumption * 600,
            selfConsumptionRate: selfCunsumptionRate,
            autarchyDegree: autantchyDegree,
        )
    )

    GridScreen(
        energyManager: FakeEnergyManager(),
        statisticsOverview: statistics
    )
    .environment(CurrentBuildingState.fake())
}
