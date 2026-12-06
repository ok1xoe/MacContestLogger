import Foundation
import MCLCore

/// The spectrum display over the network (N1MM+): „Receive spectrum data" — N1MM spectrum datagrams from SDR
/// programs on UDP 13064, shown as the external source — and „Relay Options → Broadcast on IP port(s)" — the shown
/// spectrum sent to other stations under a source name. Both are off by default, bound / sent only while the window
/// is open, never with the inert network ports (`MCL_INERT_NETWORK`); the socket work runs on its own lane.
extension WaterfallModel {

    /// The source the display shows (N1MM „Spectrum Source"). The second window (radio 2) shows radio 2's audio
    /// input; the external (UDP) source belongs to the first window.
    var activeSource: any SpectrumSource {
        let kind: SpectrumSourceKind = activeKind
        switch kind {
        case .audio:
            return audioSource
        case .external:
            return externalSource
        case .icomScope:
            return icomSource
        case .flex:
            if let flexSource {
                return flexSource
            }
            let made = FlexSpectrumSource(transport: network?.flex ?? .inert)
            flexSource = made
            return made
        default:
            if let made = madeSources[kind] {
                return made
            }
            let descriptor: SpectrumSourceDescriptor? = sourceRegistry.descriptor(for: kind)
            let made: any SpectrumSource
            if let make = descriptor?.make {
                made = make()
            } else if let make = descriptor?.makeWithContext {
                made = make(SpectrumSourceContext(spyServerConnector: network?.spyServerConnector
                                                  ?? NetworkPorts.inertSpyServer))
            } else {
                return audioSource
            }
            madeSources[kind] = made
            return made
        }
    }

    /// The shown source can be asked for another span (the options offer the span then).
    public var sourceSupportsSpan: Bool {
        activeSource.supportsSpan
    }

    /// Starts the picked registry source and stops the one shown before (the receiver audio and the UDP source are
    /// run by the window itself). A source that cannot start leaves its message for the info line.
    func applySource() {
        let kind: SpectrumSourceKind = activeKind
        let wanted: SpectrumSourceKind? = isOpen && kind != .audio && kind != .external ? kind : nil
        if wanted == nil {
            sourceError = nil
            sourceProblem = nil
        }
        let civ: IcomScopeConfig = setup.civConfig
        // The Icom scope restarts when its link options change (another port, speed or address).
        let civChanged: Bool = wanted == .icomScope && runningKind == .icomScope && civ != runningCiv
        let flexHost: String? = wanted == .flex ? setup.text(.flexHost) : nil
        guard wanted != runningKind || civChanged || flexHost != runningFlexHost else {
            // A running source may take new options (another server address) without a restart of the window.
            if wanted != nil {
                (activeSource as? any SpectrumSetupAware)?.apply(setup: setup)
            }
            return
        }
        stopSource()
        guard let wanted else { return }
        let source: any SpectrumSource = activeSource
        if let flex = source as? FlexSpectrumSource {
            flex.host = setup.text(.flexHost)
        }
        runningFlexHost = flexHost
        do {
            (source as? any SpectrumSetupAware)?.apply(setup: setup)
            if wanted == .icomScope {
                civConfig.withLock { $0 = civ }
                runningCiv = civ
            }
            try source.start()
            runningKind = wanted
        } catch {
            if let problem = error as? FlexProblem {
                sourceProblem = problem
            }
            sourceError = ErrorText.message(error)
        }
    }

    /// Stops the running registry source.
    func stopSource() {
        if let kind = runningKind {
            if kind == .icomScope {
                icomSource.stop()
            }
            if kind == .flex {
                flexSource?.stop()
            }
            madeSources[kind]?.stop()
        }
        runningKind = nil
        runningCiv = nil
        runningFlexHost = nil
        sourceError = nil
        sourceProblem = nil
    }

    /// The bound receive port (`nil` = not listening).
    public var receivePort: Int? {
        listener.map(\.boundPort)
    }

    /// Opens, moves or closes the UDP receiver to match the options (window open, receive on, a readable bind).
    func applyNetwork() {
        let setup: SpectrumSetup = self.setup
        guard isOpen, setup.flag(.udpReceive), let network, !network.isInert,
              let bind = setup.udpBindAddress else {
            stopReceiving()
            return
        }
        let key: String = bind.host + ":" + String(bind.port)
        guard key != listenerBind else { return }
        stopReceiving()
        listenerBind = key
        bindGeneration += 1
        let generation: Int = bindGeneration
        let make = network.udp.makeSpectrumListener
        let source: ExternalSpectrumSource = externalSource
        socketQueue.async { [weak self] in
            let made: Result<(any UdpListening)?, any Error> = Result {
                try make(bind.host, bind.port) { packet in
                    source.accept(packet)
                }
            }
            MainHop.post { [weak self] in
                guard let self, self.bindGeneration == generation, self.isOpen else {
                    if case .success(let listener) = made {
                        listener?.close()
                    }
                    return
                }
                switch made {
                case .success(let listener):
                    self.listener = listener
                    self.receiveError = nil
                    listener?.start()
                case .failure(let error):
                    self.receiveError = ErrorText.message(error)
                }
            }
        }
    }

    /// Closes the UDP receiver (the option went off, the window closed).
    func stopReceiving() {
        bindGeneration += 1
        listenerBind = nil
        receiveError = nil
        listener?.close()
        listener = nil
    }

    /// Waits for the socket lane (tests).
    func settleSockets() async {
        let queue: DispatchQueue = socketQueue
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                continuation.resume()
            }
        }
    }

    /// N1MM's relay: five lines a second of the shown spectrum to the targets under the relay name. An external
    /// source of the same name is not sent back out (no loop).
    func relayIfDue() {
        let setup: SpectrumSetup = self.setup
        guard isOpen, setup.flag(.relayEnabled), let network, !network.isInert else { return }
        relayCountdown -= 1
        guard relayCountdown <= 0 else { return }
        relayCountdown = 2
        let name: String = KotlinStrings.trim(setup.text(.relayName))
        if setup.source == .external, externalSource.currentName == name {
            return
        }
        let targets: [Target] = Target.parseAll(setup.text(.relayTargets))
        guard !targets.isEmpty, let frame = pipeline.currentFrame() else { return }
        let send = network.udp.sendDatagram
        socketQueue.async {
            let bytes: [UInt8] = SpectrumXml.serialize(SpectrumPacket.relay(frame, name: name.isEmpty ? "MCL" : name))
            for target in targets {
                try? send(bytes, target.host, Int(target.port))
            }
        }
    }

    /// The source names heard so far, for the picker.
    func noteHeardSources() {
        let names: [String] = externalSource.heardNames
        if names != heardSources {
            heardSources = names
        }
    }
}
