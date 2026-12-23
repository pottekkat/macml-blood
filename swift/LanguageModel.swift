import Foundation
import Synchronization

struct ServeParams: Decodable {
    let socket: String
}

let fmPath = "/usr/bin/fm"

// The fm servers this helper started. A server stops when the directory of its
// socket is removed, or when the helper exits, so it never outlives the program
// that asked for it. Once closing is set, no new server starts.
let servers = Mutex<(closing: Bool, running: [(process: Process, socket: String)])>(
    (false, []))

func stopServers() {
    let running = servers.withLock {
        $0.closing = true
        return $0.running
    }
    for server in running where server.process.isRunning {
        server.process.terminate()
    }
    for server in running {
        server.process.waitUntilExit()
        // macml made the socket's directory for this server alone; rmdir
        // leaves it if anything else is in it.
        rmdir((server.socket as NSString).deletingLastPathComponent)
    }
}

func stopServer(socket: String) {
    let stopped = servers.withLock { servers in
        let stopped = servers.running.filter { $0.socket == socket }
        servers.running.removeAll { $0.socket == socket }
        return stopped
    }
    for server in stopped where server.process.isRunning {
        server.process.terminate()
    }
}

// Stops the server at socket once the socket's directory is removed.
func stopServerWithDirectory(of socket: String) {
    let directory = (socket as NSString).deletingLastPathComponent
    let fd = open(directory, O_EVTONLY)
    guard fd >= 0 else {
        stopServer(socket: socket)
        return
    }
    let watch = DispatchSource.makeFileSystemObjectSource(
        fileDescriptor: fd, eventMask: .delete, queue: .global())
    // The handler keeps the watch alive until it has run.
    watch.setEventHandler {
        stopServer(socket: socket)
        watch.cancel()
    }
    watch.setCancelHandler { close(fd) }
    watch.activate()
    // It may have been removed before the watch began.
    if !FileManager.default.fileExists(atPath: directory) {
        stopServer(socket: socket)
        watch.cancel()
    }
}

let startServer: Handler = { line in
    let params = try decodeParams(ServeParams.self, from: line)
    guard FileManager.default.isExecutableFile(atPath: fmPath) else {
        throw RPCError(RPCError.unavailable, "\(fmPath) not found; it ships with macOS 27")
    }
    let stderr = Pipe()
    let output = Mutex(Data())
    stderr.fileHandleForReading.readabilityHandler = { handle in
        let data = handle.availableData
        if data.isEmpty {
            handle.readabilityHandler = nil
            return
        }
        output.withLock { $0 = ($0 + data).suffix(4096) }
    }
    let process = Process()
    process.executableURL = URL(filePath: fmPath)
    process.arguments = ["serve", "--socket", params.socket]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = stderr
    do {
        try servers.withLock {
            guard !$0.closing else {
                throw RPCError(RPCError.internalError, "helper is exiting")
            }
            try process.run()
            $0.running.append((process, params.socket))
        }
    } catch let error as RPCError {
        throw error
    } catch {
        throw RPCError(native: error)
    }
    stopServerWithDirectory(of: params.socket)

    while !FileManager.default.fileExists(atPath: params.socket) {
        guard process.isRunning else {
            process.waitUntilExit()
            // The handler may not have run for the last output yet.
            stderr.fileHandleForReading.readabilityHandler = nil
            let rest = (try? stderr.fileHandleForReading.readToEnd()) ?? Data()
            let message = output.withLock {
                String(decoding: ($0 + rest).suffix(4096), as: UTF8.self)
            }
            .trimmingCharacters(in: .whitespacesAndNewlines)
            throw RPCError(
                RPCError.unavailable,
                "fm serve exited with status \(process.terminationStatus)"
                    + (message.isEmpty ? "" : ": \(message)"))
        }
        do {
            try await Task.sleep(for: .milliseconds(20))
        } catch {
            process.terminate()
            process.waitUntilExit()
            throw error
        }
    }
    return Empty()
}
