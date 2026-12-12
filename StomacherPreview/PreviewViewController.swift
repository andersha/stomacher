import QuickLook
import UIKit

/// Forhåndsvisning av .stom-filer i Filer (trykk og hold, eller Quick Look):
/// tittel, teknikk og størrelse over et bilde av hele mønsteret.
final class PreviewViewController: UIViewController, QLPreviewingController {
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let imageView = UIImageView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        titleLabel.font = .preferredFont(forTextStyle: .title2)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 2
        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 0
        imageView.contentMode = .scaleAspectFit
        imageView.layer.magnificationFilter = .nearest
        imageView.accessibilityIgnoresInvertColors = true

        let stack = UIStackView(arrangedSubviews: [titleLabel, detailLabel, imageView])
        stack.axis = .vertical
        stack.spacing = 8
        stack.setCustomSpacing(16, after: detailLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -20)
        ])
    }

    func preparePreviewOfFile(at url: URL) async throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let document = try decoder.decode(PatternDocument.self, from: Data(contentsOf: url))
        // ponytail: fast 2048 px bilde; godt nok til å kjenne igjen mønsteret, ikke til å telle ruter.
        let image = PatternPDFExporter().previewImage(document: document, maximumSize: CGSize(width: 2048, height: 2048))

        loadViewIfNeeded()
        titleLabel.text = document.title
        var details = "\(document.technique.title) · \(document.width) × \(document.height) ruter · \(document.cells.count) utfylte"
        if !document.patternDescription.isEmpty {
            details += "\n\(document.patternDescription)"
        }
        detailLabel.text = details
        imageView.image = image
        imageView.accessibilityLabel = "Mønsteret \(document.title)"
    }
}
