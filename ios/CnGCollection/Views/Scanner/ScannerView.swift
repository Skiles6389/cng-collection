import AVFoundation
import PhotosUI
import SwiftUI
import UIKit
import Vision

struct ScannerView: View {
    @StateObject private var cameraController = CameraCaptureController()
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var isScanning: Bool = false
    @State private var lastScan: OCRScanResult? = nil
    @State private var scanMatches: [CatalogItem] = []
    @State private var showResultsSheet: Bool = false
    @State private var itemToAdd: CatalogItem? = nil
    @State private var statusBanner: String? = nil

    var body: some View {
        NavigationStack {
            ZStack {
                if cameraController.isCameraAvailable && cameraController.isAuthorized {
                    CameraPreviewLayerView(session: cameraController.session)
                        .ignoresSafeArea(edges: .top)
                } else {
                    noCameraPlaceholder
                }

                // Card framing guide overlay
                VStack {
                    if let banner = statusBanner {
                        Text(banner)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous).fill(Color.black.opacity(0.85)).overlay(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous).stroke(CollectorTheme.borderStrong, lineWidth: 1)))
                            .foregroundStyle(CollectorTheme.textPrimary)
                            .padding(.top, 12)
                    }

                    Spacer()

                    RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous)
                        .stroke(CollectorTheme.emerald.opacity(0.9), style: StrokeStyle(lineWidth: 3, dash: [14, 8]))
                        .frame(width: 250, height: 350)
                        .overlay(alignment: .bottom) {
                            Text("Align Pokémon card or sealed barcode")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous).fill(Color.black.opacity(0.82)).overlay(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous).stroke(CollectorTheme.border, lineWidth: 1)))
                                .foregroundStyle(.white)
                                .padding(.bottom, 12)
                        }

                    Spacer()

                    scannerControlsBar
                        .padding(.bottom, 20)
                }
            }
            .background(CollectorTheme.background.ignoresSafeArea())
            .navigationTitle("Scan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    CnGBrandTitleView(subtitle: "SCANNER")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                cameraController.startIfAuthorized()
            }
            .onDisappear {
                cameraController.stop()
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let uiImage = UIImage(data: data) {
                        await analyzeImage(uiImage)
                    }
                }
            }
            .sheet(isPresented: $showResultsSheet) {
                scanResultsSheet
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private var noCameraPlaceholder: some View {
        VStack(spacing: 12) {
            Image(systemName: cameraController.isCameraAvailable ? "camera.badge.ellipsis" : "camera.viewfinder")
                .font(.system(size: 54))
                .foregroundStyle(CollectorTheme.emerald)
            Text(cameraController.cameraStatusTitle)
                .font(.headline)
                .foregroundStyle(CollectorTheme.textPrimary)
            Text(cameraController.cameraStatusMessage)
                .font(.caption)
                .foregroundStyle(CollectorTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            if cameraController.isCameraAvailable && cameraController.permissionDenied,
               let url = URL(string: UIApplication.openSettingsURLString) {
                Link("Open Settings", destination: url)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CollectorTheme.accent)
            }
        }
    }

    private var scannerControlsBar: some View {
        HStack(spacing: 28) {
            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                VStack(spacing: 4) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.title3)
                    Text("Photos")
                        .font(.caption2)
                }
                .foregroundStyle(.white)
                .frame(width: 64, height: 54)
                .background(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous).fill(Color.black.opacity(0.55)))
            }

            Button {
                cameraController.capturePhoto { image in
                    guard let image else {
                        statusBanner = "Capture failed — try Photos picker or retry."
                        return
                    }
                    Task { await analyzeImage(image) }
                }
            } label: {
                ZStack {
                    Circle()
                        .stroke(.white, lineWidth: 4)
                        .frame(width: 72, height: 72)
                    Circle()
                        .fill(isScanning ? CollectorTheme.gold : CollectorTheme.emerald)
                        .frame(width: 58, height: 58)
                    if isScanning {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: "viewfinder")
                            .font(.title2.bold())
                            .foregroundStyle(.black)
                    }
                }
            }
            .disabled(isScanning || !cameraController.isCameraAvailable || !cameraController.isAuthorized)

            Button {
                cameraController.toggleTorch()
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: cameraController.isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                        .font(.title3)
                    Text("Flash")
                        .font(.caption2)
                }
                .foregroundStyle(cameraController.isTorchOn ? CollectorTheme.gold : .white)
                .frame(width: 64, height: 54)
                .background(RoundedRectangle(cornerRadius: CollectorTheme.radius, style: .continuous).fill(Color.black.opacity(0.55)))
            }
        }
    }

    private var scanResultsSheet: some View {
        NavigationStack {
            List {
                if let scan = lastScan {
                    Section("Detected On-Device") {
                        LabeledContent("Query", value: scan.searchQuery.isEmpty ? "None detected" : scan.searchQuery)
                        LabeledContent("Language", value: scan.detectedLanguage.fullName)
                        if let num = scan.collectorNumber {
                            LabeledContent("Collector #", value: num)
                        }
                        if let code = scan.barcode {
                            LabeledContent("Barcode", value: code)
                        }
                    }
                }

                Section("Matches (\(scanMatches.count))") {
                    if scanMatches.isEmpty {
                        Text("No exact matches found. Try better lighting or search manually in the Search tab.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(scanMatches) { item in
                            HStack {
                                NavigationLink {
                                    ItemDetailView(initialItem: item)
                                } label: {
                                    CatalogRowView(item: item)
                                }
                                Button {
                                    itemToAdd = item
                                } label: {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(CollectorTheme.emerald)
                                }
                                .buttonStyle(.plain)
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                    }
                }
            }
            .navigationTitle("Scan Results")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showResultsSheet = false }
                }
            }
            // Presented from inside the results sheet: a sibling .sheet on ScannerView can't appear
            // while the results sheet is showing.
            .sheet(item: $itemToAdd) { item in
                AddItemSheet(catalogItem: item)
            }
        }
    }

    @MainActor
    private func analyzeImage(_ uiImage: UIImage) async {
        guard let cgImage = uiImage.cgImage else { return }
        isScanning = true
        statusBanner = "Reading card with on-device Vision..."
        defer { isScanning = false }

        let (lines, barcode) = await Task.detached(priority: .userInitiated) {
            Self.runVisionRequests(on: cgImage)
        }.value

        let parsed = CardOCRParser.parse(lines: lines, barcode: barcode)
        lastScan = parsed

        if let code = parsed.barcode, SearchQueryParser.isBarcode(code) {
            // A detected UPC/EAN takes priority over whatever text is printed on the box.
            statusBanner = "Looking up barcode \(code)..."
            var matches = await TcgcsvClient.shared.lookupBarcode(code)
            if matches.isEmpty {
                // Fall back to sealed text search using the words read from the packaging.
                let text = [parsed.probableName].compactMap { $0 }.joined(separator: " ")
                if !text.isEmpty {
                    matches = await TcgcsvClient.shared.searchSealed(query: text, limit: 15)
                }
            }
            scanMatches = matches
            statusBanner = matches.isEmpty ? "No product found for barcode \(code)." : nil
        } else if parsed.searchQuery.isEmpty {
            statusBanner = "Couldn't read text — hold closer or use Photos."
            scanMatches = []
        } else {
            statusBanner = "Searching \"\(parsed.searchQuery)\"..."
            let filter: SearchFilterType = parsed.detectedLanguage == .japanese ? .japanese : .all
            do {
                scanMatches = try await PricingAPIClient.shared.search(query: parsed.searchQuery, type: filter, limit: 15)
                statusBanner = nil
            } catch {
                scanMatches = []
                statusBanner = "Search failed — check your connection and try again."
            }
        }
        showResultsSheet = true
    }

    private nonisolated static func runVisionRequests(on cgImage: CGImage) -> ([String], String?) {
        var recognizedLines: [String] = []
        var detectedBarcode: String? = nil

        let textReq = VNRecognizeTextRequest { req, _ in
            let obs = (req.results as? [VNRecognizedTextObservation]) ?? []
            recognizedLines = obs.compactMap { $0.topCandidates(1).first?.string }
        }
        textReq.recognitionLevel = .accurate
        textReq.recognitionLanguages = ["en-US", "ja-JP"]
        textReq.usesLanguageCorrection = true

        let barcodeReq = VNDetectBarcodesRequest { req, _ in
            let obs = (req.results as? [VNBarcodeObservation]) ?? []
            detectedBarcode = obs.first?.payloadStringValue
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([textReq, barcodeReq])
        return (recognizedLines, detectedBarcode)
    }
}

final class CameraCaptureController: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    @Published var isAuthorized = false
    @Published var isCameraAvailable = false
    @Published var isTorchOn = false
    @Published var permissionDenied = false
    /// Set once the first availability check ran, so the placeholder doesn't flash "unavailable" on launch.
    @Published var didCheckAvailability = false

    var cameraStatusTitle: String {
        if !didCheckAvailability { return "Starting Camera…" }
        if !isCameraAvailable { return "Camera Unavailable" }
        if permissionDenied { return "Camera Access Denied" }
        return "Starting Camera…"
    }

    var cameraStatusMessage: String {
        if !didCheckAvailability { return "Checking camera access." }
        if !isCameraAvailable { return "This device has no camera available. Pick a card photo from your library to scan it." }
        if permissionDenied { return "Camera access denied — enable camera access for CnG Collection in Settings, or pick a card photo from your library." }
        return "Waiting for camera permission. You can also pick a card photo from your library."
    }

    private let photoOutput = AVCapturePhotoOutput()
    private var captureCompletion: ((UIImage?) -> Void)?
    private var isConfigured = false

    func startIfAuthorized() {
        didCheckAvailability = true
        guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil else {
            isCameraAvailable = false
            return
        }
        isCameraAvailable = true

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            isAuthorized = true
            permissionDenied = false
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    self.isAuthorized = granted
                    self.permissionDenied = !granted
                    if granted { self.configureAndStart() }
                }
            }
        default:
            isAuthorized = false
            permissionDenied = true
        }
    }

    private func configureAndStart() {
        if !isConfigured {
            session.beginConfiguration()
            session.sessionPreset = .photo
            if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
               let input = try? AVCaptureDeviceInput(device: device),
               session.canAddInput(input) {
                session.addInput(input)
            }
            if session.canAddOutput(photoOutput) {
                session.addOutput(photoOutput)
            }
            session.commitConfiguration()
            isConfigured = true
        }
        DispatchQueue.global(qos: .userInitiated).async {
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func stop() {
        DispatchQueue.global(qos: .userInitiated).async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func toggleTorch() {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              device.hasTorch else { return }
        try? device.lockForConfiguration()
        if device.torchMode == .on {
            device.torchMode = .off
            isTorchOn = false
        } else {
            try? device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            isTorchOn = true
        }
        device.unlockForConfiguration()
    }

    func capturePhoto(completion: @escaping (UIImage?) -> Void) {
        captureCompletion = completion
        let settings = AVCapturePhotoSettings()
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image = photo.fileDataRepresentation().flatMap(UIImage.init(data:))
        DispatchQueue.main.async {
            self.captureCompletion?(image)
            self.captureCompletion = nil
        }
    }
}

struct CameraPreviewLayerView: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {}

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
