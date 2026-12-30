import AppKit
import simd

@MainActor
final class Dashboard {
    private let metrics = ["Длина", "Прирост", "Рекорд", "Партия · мин:с", "Симуляция · ×", "Зрение · Гц", "Курсор · мс"]
    private let states = ["Игровой экран", "Автоуправление", "Модель", "Запись"]
    private let inputNames = ["LC10a · еда", "LPLC2 · угроза", "T4a · поток"]
    private let neuralNames = ["LC10a", "LPLC2", "T4a", "DNa12", "DNp01"]
    private let outputNames = ["Поворот · ±1", "Ускорение", "Импульсы / 1 мс"]
    private let scoreNames = ["Ранг", "Итоговая длина"]
    private var metricValues: [NSTextField] = []
    private var stateValues: [NSTextField] = []
    private var inputs: [[NSTextField]] = []
    private var activity: [[NSTextField]] = []
    private var outputs: [[NSTextField]] = []

    static func row(_ views: [NSView], equally: Bool = false) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.distribution = equally ? .fillEqually : .fill
        stack.spacing = 11
        return stack
    }

    static func column(_ views: [NSView], spacing: CGFloat = 4) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        return stack
    }

    private func label(_ text: String, size: CGFloat, value: Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = value ? .monospacedDigitSystemFont(ofSize: size, weight: .medium) : .systemFont(ofSize: size)
        field.lineBreakMode = .byTruncatingTail
        field.textColor = value ? .labelColor : .secondaryLabelColor
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    private func strip(_ names: [String], size: CGFloat) -> (NSView, [NSTextField]) {
        let values = names.map { _ in label("—", size: size, value: true) }
        let tiles = zip(names, values).map { name, value in
            let column = Self.column([label(name, size: 10), value])
            value.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
            return column
        }
        return (Self.row(tiles, equally: true), values)
    }

    func metricStrip() -> NSView {
        let (stack, fields) = strip(metrics, size: 22)
        metricValues = fields
        return stack
    }

    func stateStrip() -> NSView {
        let (stack, fields) = strip(states, size: 13)
        stateValues = fields
        return stack
    }

    private func table(_ title: String, labels: [String], bilateral: Bool) -> (NSView, [[NSTextField]]) {
        let fields = labels.map { _ in (0..<(bilateral ? 2 : 1)).map { _ in label("—", size: 11, value: true) } }
        let header = [label(title, size: 11)] + (bilateral ? [label("Лево", size: 10), label("Право", size: 10)] : [])
        let empty = (labels.count..<max(5,labels.count)).map { _ in header.map { _ in label("", size: 11) } }
        let grid = NSGridView(views: [header] + zip(labels, fields).map { [label($0.0, size: 11)] + $0.1 } + empty)
        grid.rowSpacing = 3
        grid.columnSpacing = 7
        grid.xPlacement = .fill
        for row in 0..<grid.numberOfRows { grid.row(at: row).height = 14 }
        for i in 1..<grid.numberOfColumns {
            grid.column(at: i).width = bilateral ? 45 : 72
            for row in 1..<grid.numberOfRows {
                (grid.cell(atColumnIndex: i, rowIndex: row).contentView as? NSTextField)?.alignment = .right
            }
        }
        return (grid, fields)
    }

    func rateTables() -> NSView {
        let (a, af) = table("СТИМУЛ · Гц", labels: inputNames + inputNames.map { $0 + " запр." }, bilateral: true)
        let (b, bf) = table("ИЗМЕРЕНО · Гц", labels: neuralNames, bilateral: true)
        let (c, cf) = table("МОТОРНЫЙ ВЫХОД", labels: outputNames, bilateral: false)
        let (d, df) = table("СЧЁТ", labels: scoreNames, bilateral: false)
        inputs = af; activity = bf; outputs = cf + df
        let stack = Self.row([a, b, c, d], equally: true)
        stack.alignment = .top
        return stack
    }

    func show(metrics: [String], states: [String], neural: NeuralSample?, outputValues: [String], live: Bool) {
        func fill(_ fields: [NSTextField], _ values: [String]) {
            for (field, value) in zip(fields, values) where field.stringValue != value { field.stringValue = value }
        }
        fill(metricValues, metrics)
        fill(stateValues, states)
        func rates(_ fields: [[NSTextField]], _ values: [[Float]]) {
            for (row, fields) in fields.enumerated() {
                for (column, field) in fields.enumerated() {
                    field.textColor = live ? .labelColor : .secondaryLabelColor
                    let value = row < values.count && column < values[row].count
                        ? String(format: "%.1f", values[row][column]) : "—"
                    if field.stringValue != value { field.stringValue = value }
                }
            }
        }
        rates(inputs, neural.map { $0.sensoryInputHz + $0.requestedInputHz } ?? [])
        rates(activity, neural.map { $0.sensoryOutputHz + [$0.steeringOutputHz, $0.escapeOutputHz] } ?? [])
        fill(outputs.flatMap { $0 }, outputValues)
    }
}
