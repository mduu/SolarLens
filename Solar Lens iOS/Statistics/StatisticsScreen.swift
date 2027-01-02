import Charts
import SwiftUI

struct StatisticsScreen: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(CurrentBuildingState.self) var buildingState: CurrentBuildingState
    @State private var viewModel = StatisticsViewModel()
    @State private var showValues = false
    /// The step this screen's own width falls into — the sidebar has already
    /// taken its share of the window.
    @State private var layout: LayoutWidth = .compact

    /// A wide window shows every chart style of the period at once instead of
    /// making the user pick one.
    private var showsAllCharts: Bool {
        layout == .wide && chartStyles.count > 1
    }

    private var chartHeight: CGFloat { layout == .compact ? 200 : 260 }

    /// The marks the charts draw. Refreshed when the window changes and after
    /// a load, so a render triggered by anything else does not hand Swift
    /// Charts a freshly built series to lay out again.
    @State private var intradayData = MainData(data: [])
    @State private var intradayBatteries: [BatteryHistory] = []
    @State private var barMarks: [DayStatistic] = []
    @State private var visibleBars: [DayStatistic] = []
    @State private var mapMarks: [DayStatistic] = []
    @State private var futureShading: ChartFutureShading?

    /// Which chart each period draws.
    private var chartPreferences = StatisticsChartPreferences()

    // Persisted series visibility per period
    @AppStorage("stats.week.showProduction") private var weekShowProduction = true
    @AppStorage("stats.week.showConsumption") private var weekShowConsumption = true
    @AppStorage("stats.week.showImport") private var weekShowImport = true
    @AppStorage("stats.week.showExport") private var weekShowExport = true

    @AppStorage("stats.month.showProduction") private var monthShowProduction = true
    @AppStorage("stats.month.showConsumption") private var monthShowConsumption = true
    @AppStorage("stats.month.showImport") private var monthShowImport = true
    @AppStorage("stats.month.showExport") private var monthShowExport = true

    @AppStorage("stats.year.showProduction") private var yearShowProduction = true
    @AppStorage("stats.year.showConsumption") private var yearShowConsumption = true
    @AppStorage("stats.year.showImport") private var yearShowImport = true
    @AppStorage("stats.year.showExport") private var yearShowExport = true

    @AppStorage("stats.overall.showProduction") private var overallShowProduction = true
    @AppStorage("stats.overall.showConsumption") private var overallShowConsumption = true
    @AppStorage("stats.overall.showImport") private var overallShowImport = true
    @AppStorage("stats.overall.showExport") private var overallShowExport = true

    @AppStorage("stats.custom.showProduction") private var customShowProduction = true
    @AppStorage("stats.custom.showConsumption") private var customShowConsumption = true
    @AppStorage("stats.custom.showImport") private var customShowImport = true
    @AppStorage("stats.custom.showExport") private var customShowExport = true

    @AppStorage("stats.today.showProduction") private var todayShowProduction = true
    @AppStorage("stats.today.showConsumption") private var todayShowConsumption = true
    @AppStorage("stats.today.showBatteryLevel") private var todayShowBatteryLevel = true
    @AppStorage("stats.today.showBatteryCharge") private var todayShowBatteryCharge = true
    @AppStorage("stats.today.showBatteryDischarge") private var todayShowBatteryDischarge = true

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Period filter (sticky)
                VStack(spacing: 12) {
                    Picker("Period", selection: $viewModel.selectedPeriod) {
                        ForEach(StatisticsPeriod.allCases) { period in
                            Text(period.localizedName).tag(period)
                        }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.large)
                    .frame(maxWidth: 720)
                    .padding(.horizontal)

                    // Custom date range + resolution
                    if viewModel.selectedPeriod == .custom {
                        VStack(spacing: 6) {
                            // Row 1: date range + export
                            HStack {
                                DatePicker(
                                    "From",
                                    selection: $viewModel.customStartDate,
                                    displayedComponents: .date
                                )
                                .labelsHidden()

                                Image(systemName: "arrow.right")
                                    .foregroundStyle(.secondary)

                                DatePicker(
                                    "To",
                                    selection: $viewModel.customEndDate,
                                    displayedComponents: .date
                                )
                                .labelsHidden()

                                Spacer()

                                valuesButton
                            }

                            // Row 2: resolution picker
                            Picker("Resolution", selection: $viewModel.customResolution) {
                                ForEach(CustomResolution.allCases) { res in
                                    Text(res.localizedName).tag(res)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                        .padding(.horizontal)
                    }

                    // Time navigation + export for the fixed periods
                    HStack(spacing: 12) {
                        timeNavigation
                        if viewModel.selectedPeriod != .custom {
                            valuesButton
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.top, 8)
                .padding(.bottom, 8)

                // Scrollable content
                ScrollView {
                    VStack(spacing: 16) {
                        statisticsContent
                    }
                }
            }
            .navigationBarHidden(true)
            .environment(\.layoutWidth, layout)
            .onGeometryChange(for: LayoutWidth.self) { proxy in
                LayoutWidth.from(
                    width: proxy.size.width,
                    horizontal: horizontalSizeClass,
                    vertical: verticalSizeClass
                )
            } action: { newValue in
                layout = newValue
            }
        }
        .onChange(of: viewModel.selectedPeriod) {
            viewModel.periodChanged()
            refreshChartData()
        }
        .onChange(of: windowIdentity) {
            // The marks on screen belong to the window that was just left.
            // Swap them for whatever is already on hand for the new one before
            // the next frame — otherwise a month's daily bars are drawn into
            // the year's axis until the load below has finished.
            refreshChartData()
        }
        .task(id: windowIdentity) {
            // Scrolling walks through windows quickly; settle first so a flick
            // does not fire a request per window passed.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            // Bars first: the map's finer buckets take a good deal longer, and
            // the other charts should not sit empty waiting for them.
            await viewModel.loadWindow()
            refreshChartData()
            if chartStyle == .map || showsAllCharts {
                guard !Task.isCancelled else { return }
                await viewModel.loadWindow(includingMap: true)
                refreshChartData()
            }
            guard !Task.isCancelled else { return }
            await viewModel.loadTotals(
                includingBattery: buildingState.overviewData.hasAnyBattery
            )
        }
        .task(id: viewModel.selectedPeriod) {
            guard viewModel.selectedPeriod == .overall else { return }
            await viewModel.loadLifetimeStatistics()
        }
        .task {
            await viewModel.loadEarliestDate()
        }
    }

    private func refreshChartData() {
        intradayData.data = viewModel.intraday.marks(around: viewModel.window, paddingDays: 0)
        intradayBatteries = viewModel.intraday.batteryMarks(around: viewModel.window, paddingDays: 0)
        barMarks = viewModel.visibleBuckets
        visibleBars = viewModel.visibleBuckets
        mapMarks = viewModel.mapBuckets
        futureShading = ChartFutureShading(window: viewModel.window)
    }

    /// Changes to this restart the loading task: the window moved, the
    /// buckets it is cut into changed, or the chart style did — the map needs
    /// finer buckets than the other styles load.
    private var windowIdentity: String {
        let window = viewModel.window
        return "\(viewModel.selectedPeriod.rawValue)|\(window.lowerBound.timeIntervalSince1970)|\(window.upperBound.timeIntervalSince1970)|\(viewModel.customResolution.rawValue)|\(showsAllCharts ? "all" : chartStyle.rawValue)"
    }

    // MARK: - Time navigation

    @ViewBuilder
    private var timeNavigation: some View {
        if let navigator = viewModel.navigator {
            ChartTimeHeader(
                navigator: navigator,
                isLoading: viewModel.isLoading || viewModel.isLoadingTotals
            )
        } else {
            // Custom range: the pickers set how long the window is, these
            // buttons move it — one whole range per tap.
            HStack(spacing: 8) {
                Button {
                    withAnimation(.snappy) { viewModel.stepCustomRange(by: -1) }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.title3)
                        .frame(width: 30, height: 30)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canStepCustomBack)
                .foregroundStyle(
                    viewModel.canStepCustomBack ? Color.primary : Color.secondary.opacity(0.35)
                )
                .accessibilityLabel("Previous period")

                HStack(spacing: 6) {
                    Text(viewModel.windowLabel)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    if viewModel.isLoading || viewModel.isLoadingTotals {
                        ProgressView()
                            .controlSize(.mini)
                    }
                }
                .frame(maxWidth: .infinity)

                Button {
                    withAnimation(.snappy) { viewModel.stepCustomRange(by: 1) }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.title3)
                        .frame(width: 30, height: 30)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canStepCustomForward)
                .foregroundStyle(
                    viewModel.canStepCustomForward ? Color.primary : Color.secondary.opacity(0.35)
                )
                .accessibilityLabel("Next period")
            }
        }
    }

    /// Left/right swipe switches the period. Bound to a minimum distance well
    /// above the chart's own scrolling so the two do not fight.
    private var periodSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 50, coordinateSpace: .local)
            .onEnded { value in
                let horizontal = value.translation.width
                let vertical = value.translation.height
                guard abs(horizontal) > abs(vertical) else { return }

                let periods = StatisticsPeriod.allCases
                guard let index = periods.firstIndex(of: viewModel.selectedPeriod) else { return }

                if horizontal < 0, index < periods.count - 1 {
                    withAnimation { viewModel.selectedPeriod = periods[index + 1] }
                } else if horizontal > 0 {
                    if index > 0 {
                        withAnimation { viewModel.selectedPeriod = periods[index - 1] }
                    } else {
                        // At the today (first-period) boundary,
                        // the right-swipe leaves Statistics and
                        // jumps to the previous top-level tab
                        // per TopLevelTabOrder. Mirrors the
                        // swipe-back semantics of the other tabs.
                        let order = TopLevelTabOrder.tabs
                        if let i = order.firstIndex(of: .statistics), i > 0 {
                            withAnimation {
                                TabSelection.shared.selectedTab = order[i - 1]
                            }
                        }
                    }
                }
            }
    }

    // MARK: - Current period series toggles

    private var showProduction: Binding<Bool> {
        switch viewModel.selectedPeriod {
        case .week: return $weekShowProduction
        case .month: return $monthShowProduction
        case .year: return $yearShowProduction
        case .overall: return $overallShowProduction
        case .custom: return $customShowProduction
        default: return .constant(true)
        }
    }
    private var showConsumption: Binding<Bool> {
        switch viewModel.selectedPeriod {
        case .week: return $weekShowConsumption
        case .month: return $monthShowConsumption
        case .year: return $yearShowConsumption
        case .overall: return $overallShowConsumption
        case .custom: return $customShowConsumption
        default: return .constant(true)
        }
    }
    private var showImport: Binding<Bool> {
        switch viewModel.selectedPeriod {
        case .week: return $weekShowImport
        case .month: return $monthShowImport
        case .year: return $yearShowImport
        case .overall: return $overallShowImport
        case .custom: return $customShowImport
        default: return .constant(true)
        }
    }
    private var showExport: Binding<Bool> {
        switch viewModel.selectedPeriod {
        case .week: return $weekShowExport
        case .month: return $monthShowExport
        case .year: return $yearShowExport
        case .overall: return $overallShowExport
        case .custom: return $customShowExport
        default: return .constant(true)
        }
    }

    // MARK: - Chart style

    /// The styles the current period can be drawn in.
    private var chartStyles: [StatisticsChartStyle] {
        StatisticsChartPreferences.styles(for: viewModel.selectedPeriod)
    }

    /// The style on screen. A remembered choice the period does not offer
    /// falls back to the flow diagram.
    private var chartStyle: StatisticsChartStyle {
        let stored = chartPreferences.style(for: viewModel.selectedPeriod).wrappedValue
        return chartStyles.contains(stored) ? stored : .flow
    }

    // MARK: - Values table

    /// The series the chart is drawing right now — the table shows a column
    /// per bar on screen and nothing else. The other styles are built from
    /// all four, so they list all four.
    private var enabledSeries: [StatisticsSeries] {
        guard chartStyle == .bars else { return StatisticsSeries.allCases }

        var result: [StatisticsSeries] = []
        if showProduction.wrappedValue { result.append(.production) }
        if showConsumption.wrappedValue { result.append(.consumption) }
        if showImport.wrappedValue { result.append(.imported) }
        if showExport.wrappedValue { result.append(.exported) }
        return result
    }

    /// Bars carry no tooltip on a touch screen, so the figures behind them get
    /// a button of their own. Only the bar chart has them; the intraday chart
    /// on the Today tab is a different shape of data.
    @ViewBuilder
    private var valuesButton: some View {
        if let bucket = viewModel.bucket {
            Button {
                showValues = true
            } label: {
                Image(systemName: "list.bullet.rectangle")
            }
            .tint(.primary)
            .accessibilityLabel("Values")
            .popover(isPresented: $showValues) {
                ChartValuesSheet(
                    title: viewModel.windowLabel,
                    rows: visibleBars,
                    bucket: bucket.calendarComponent,
                    series: enabledSeries,
                    exportFile: exportFile
                )
                .presentationCompactAdaptation(.sheet)
            }
        }
    }

    // MARK: - Export

    /// Writes what the chart is showing to a file. Handed to the values sheet,
    /// which is where exporting is offered from — the figures are on screen
    /// there, so the file is described by what the user just read.
    private func exportFile(format: ExportFormat) async -> URL? {
        do {
            // High-resolution export: one timestamped row per interval.
            if let intervals = await viewModel.intervalDataForExport() {
                return try StatisticsExporter.exportIntervals(
                    data: intervals, format: format
                )
            }

            guard let data = viewModel.exportableData, !data.isEmpty else { return nil }
            return try StatisticsExporter.export(
                data: data,
                periodLabel: viewModel.selectedPeriod.rawValue,
                format: format
            )
        } catch {
            // Silently fail — file write errors are unlikely for temp directory
            return nil
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var statisticsContent: some View {
        // Today: intraday area chart, scrollable day by day
        if viewModel.selectedPeriod == .today {
            todayContent
        }

        // Every other period: the buckets in the window, drawn in the style
        // the user picked for this period
        if let bucket = viewModel.bucket {
            if showsAllCharts {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())],
                    spacing: 16
                ) {
                    ForEach(chartStyles) { style in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(style.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)

                            chart(style, bucket: bucket)
                                .frame(maxHeight: .infinity, alignment: .top)
                        }
                        .cardStyle()
                    }
                }
                .padding(.horizontal)
            } else {
                VStack(spacing: 8) {
                    if chartStyles.count > 1 {
                        HStack {
                            Spacer()
                            StatisticsChartStylePicker(
                                styles: chartStyles,
                                selection: chartPreferences.style(for: viewModel.selectedPeriod)
                            )
                        }
                    }

                    chart(chartStyle, bucket: bucket)
                }
                .padding(.horizontal)
            }
        }

        // Overall: lifetime stats with eco meter
        if viewModel.selectedPeriod == .overall,
           let stats = viewModel.lifetimeStatistics
        {
            EcoMeterCard(totalProduction: stats.production ?? 0)
                .padding(.horizontal)
        }

        StatisticsEnergyCards(
            statistics: viewModel.windowStatistics,
            batteryCharged: viewModel.batteryTotals?.charged,
            batteryDischarged: viewModel.batteryTotals?.discharged,
            carCharged: viewModel.carCharged,
            heatpumpConsumed: viewModel.heatpumpConsumed,
            boilerConsumed: viewModel.boilerConsumed,
            isCurrentlyCharging: viewModel.isCurrentlyCharging,
            hasBattery: buildingState.overviewData.hasAnyBattery,
            hasCarChargingStation: buildingState.overviewData.hasAnyCarChargingStation,
            hasHeatpump: buildingState.overviewData.hasAnyHeatpump,
            hasBoiler: buildingState.overviewData.hasAnyBoiler,
            // Every style but the classic bars shares the intraday chart's
            // colours.
            isIntraday: viewModel.selectedPeriod == .today || showsAllCharts || chartStyle != .bars,
            gridImportOverride: viewModel.measuredGrid?.imported,
            gridExportOverride: viewModel.measuredGrid?.exported
        )
        // The charts own horizontal drags now, so period switching only
        // listens below them.
        .simultaneousGesture(periodSwipeGesture)

        if viewModel.auxTotalsUnavailable {
            Text(
                "Solar Manager reports car charging, heat pump and boiler consumption per device only — for ranges up to one year."
            )
            .font(.caption2)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal)
        }
    }

    /// One chart style for the visible window.
    @ViewBuilder
    private func chart(
        _ style: StatisticsChartStyle, bucket: BucketStatisticsStore.Bucket
    ) -> some View {
        switch style {
        case .flow:
            EnergyFlowDiagram(totals: viewModel.windowTotals, height: chartHeight)
                .timePaging(barChartScrollConfig)
        case .balance:
            EnergyBalanceChart(
                data: visibleBars,
                xUnit: bucket.calendarComponent,
                xLabelFormat: xLabelFormat,
                chartHeight: chartHeight,
                scrollConfig: barChartScrollConfig,
                visibleUnitCount: visibleUnitCount,
                futureShading: futureShading
            )
        case .map:
            mapContent
        case .bars:
            FilterableBarChart(
                data: barMarks,
                xUnit: bucket.calendarComponent,
                xLabelFormat: xLabelFormat,
                showProduction: showProduction,
                showConsumption: showConsumption,
                showImport: showImport,
                showExport: showExport,
                chartHeight: chartHeight,
                visibleData: visibleBars,
                scrollConfig: barChartScrollConfig,
                visibleUnitCount: visibleUnitCount,
                futureShading: futureShading
            )
        }
    }

    /// The map in the shape that suits the period: hours of a week, days of
    /// a month or a year, months of every year on record.
    @ViewBuilder
    private var mapContent: some View {
        switch viewModel.selectedPeriod {
        case .week:
            EfficiencyHeatMap(
                rows: EfficiencyHeatMap.weekByHour(mapMarks, week: viewModel.window),
                columnLabels: EfficiencyHeatMap.hourColumnLabels,
                cellHeight: 18,
                metric: chartPreferences.metric,
                scrollConfig: barChartScrollConfig
            )
        case .month:
            AutarkyCalendarView(
                data: mapMarks,
                month: viewModel.window.lowerBound,
                metric: chartPreferences.metric,
                scrollConfig: barChartScrollConfig
            )
        case .year:
            EfficiencyHeatMap(
                rows: EfficiencyHeatMap.yearByDay(mapMarks, year: viewModel.window.lowerBound),
                columnLabels: EfficiencyHeatMap.dayColumnLabels,
                metric: chartPreferences.metric,
                scrollConfig: barChartScrollConfig
            )
        case .overall:
            EfficiencyHeatMap(
                rows: EfficiencyHeatMap.yearsByMonth(mapMarks),
                columnLabels: EfficiencyHeatMap.monthColumnLabels,
                cellHeight: 26,
                showsValues: true,
                metric: chartPreferences.metric,
                scrollConfig: barChartScrollConfig
            )
        case .today, .custom:
            EmptyView()
        }
    }

    /// The bar charts plot raw dates, so their scroll domain needs no
    /// time-zone shift — unlike the intraday chart below.
    private var barChartScrollConfig: ChartTimeScrollConfig? {
        viewModel.navigator?.scrollConfig()
    }

    /// Buckets the visible window spans, whether or not they have happened.
    /// Keeps the axis stride steady while the current period fills up.
    private var visibleUnitCount: Int? {
        guard let bucket = viewModel.bucket else { return nil }
        let window = viewModel.window
        let component = bucket.calendarComponent
        return Calendar.current
            .dateComponents([component], from: window.lowerBound, to: window.upperBound)
            .value(for: component)
    }

    private var xLabelFormat: XLabelFormat {
        switch viewModel.selectedPeriod {
        case .week: .weekday
        case .month: .dayOfMonth
        case .year: .monthInYear
        case .overall: .year
        case .custom: viewModel.customResolution.chartXLabelFormat
        case .today: .dayOfMonth
        }
    }

    /// Today: the intraday chart, and beside it — where there is room — where
    /// the day's energy came from and went.
    @ViewBuilder
    private var todayContent: some View {
        if layout == .compact {
            todayChart
                .padding(.horizontal)
                .padding(.bottom, 8)
        } else {
            let stack = layout == .wide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                : AnyLayout(VStackLayout(spacing: 16))

            stack {
                todayChart
                    .cardStyle()

                VStack(alignment: .leading, spacing: 10) {
                    Text(StatisticsChartStyle.flow.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)

                    EnergyFlowDiagram(
                        totals: viewModel.windowTotals,
                        height: layout == .wide ? 420 : 260
                    )
                }
                .cardStyle()
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
    }

    private var todayChart: some View {
        VStack(spacing: 8) {
            OverviewChart(
                consumption: intradayData,
                batteries: intradayBatteries,
                isSmall: true,
                showProduction: todayShowProduction,
                showConsumption: todayShowConsumption,
                showBatteryCharge: todayShowBatteryCharge,
                showBatteryDischange: todayShowBatteryDischarge,
                showBatteryPercentage: todayShowBatteryLevel,
                scrollConfig: viewModel.navigator?.scrollConfig(),
                yMaxOverride: todayYMax,
                futureShading: futureShading
            )
            .frame(height: layout == .compact ? 200 : (layout == .wide ? 380 : 320))

            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    SeriesToggle(label: "Production", color: .yellow, isOn: $todayShowProduction)
                    SeriesToggle(label: "Consumption", color: .teal, isOn: $todayShowConsumption)
                }
                HStack(spacing: 6) {
                    SeriesToggle(label: "Battery %", color: .green, isOn: $todayShowBatteryLevel)
                    SeriesToggle(label: "Charged", color: .purple, isOn: $todayShowBatteryCharge)
                    SeriesToggle(label: "Discharged", color: .indigo, isOn: $todayShowBatteryDischarge)
                }
            }
        }
    }

    /// Peak of the visible day, so scrolling onto an overcast day does not
    /// squash its curve against a sunny neighbour's axis.
    private var todayYMax: Double? {
        let peak = viewModel.intraday.items(in: viewModel.window)
            .map { max($0.productionWatts, $0.consumptionWatts) / 1000 }
            .max()
        guard let peak, peak > 0.005 else { return nil }
        return peak * 1.1
    }

}

#Preview {
    StatisticsScreen()
        .environment(
            CurrentBuildingState.fake(
                overviewData: OverviewData.fake()
            )
        )
}
