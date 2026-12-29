import Foundation

/// 外部命令的运行结果。
struct CLIResult: Sendable {
    /// 退出码。
    var status: Int32
    /// 标准输出。
    var output: String
    /// 标准错误。
    var errorOutput: String
}

/// 没能运行完的原因。
enum CLIFailure: Error {
    case launch, timedOut
}

/// 运行一次外部命令：边运行边读取输出，支持超时和取消。
final class CLIProcess: @unchecked Sendable {
    private static let killDelay: TimeInterval = 2
    private static let drainDelay: TimeInterval = 1

    private let process = Process()
    private let outputPipe = Pipe()
    private let errorPipe = Pipe()
    private let lock = NSLock()
    private let wakeUp = DispatchSemaphore(value: 0)
    private let exited = DispatchSemaphore(value: 0)
    private let drained = DispatchGroup()
    private var output = Data()
    private var errorOutput = Data()
    private var isCancelled = false
    private var isAnswered = false
    private let input: String?
    private let isComplete: (@Sendable (String) -> Bool)?
    private let inputPipe = Pipe()

    /// 准备命令。
    /// - Parameters:
    ///   - input: 启动后写入标准输入的内容；nil 时标准输入接空设备。
    ///   - isComplete: 输出满足条件时就结束命令；nil 表示等它自己退出。
    init(
        executable: URL, arguments: [String], environment: [String: String], directory: URL, input: String? = nil,
        isComplete: (@Sendable (String) -> Bool)? = nil
    ) {
        self.input = input
        self.isComplete = isComplete
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = directory
        if input == nil {
            process.standardInput = FileHandle.nullDevice
        } else {
            process.standardInput = inputPipe
        }
        process.standardOutput = outputPipe
        process.standardError = errorPipe
    }

    /// 运行到结束。没能启动或超时抛出 ``CLIFailure``，取消抛出 `CancellationError`。
    func run(timeout: TimeInterval) async throws -> CLIResult {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(with: Result { try self.runBlocking(timeout: timeout) })
                }
            }
        } onCancel: {
            lock.withLock { isCancelled = true }
            wakeUp.signal()
        }
    }

    private func runBlocking(timeout: TimeInterval) throws -> CLIResult {
        if lock.withLock({ isCancelled }) { throw CancellationError() }
        process.terminationHandler = { [wakeUp, exited] _ in
            exited.signal()
            wakeUp.signal()
        }
        collect(outputPipe) { data in
            self.output.append(data)
            guard let isComplete = self.isComplete, !self.isAnswered,
                isComplete(String(decoding: self.output, as: UTF8.self))
            else { return }
            self.isAnswered = true
            self.wakeUp.signal()
        }
        collect(errorPipe) { self.errorOutput.append($0) }
        defer { stopCollecting() }
        do {
            try process.run()
        } catch {
            throw CLIFailure.launch
        }
        send()
        let waited = wakeUp.wait(timeout: .now() + timeout)
        if lock.withLock({ isCancelled }) {
            stop()
            throw CancellationError()
        }
        if waited == .timedOut {
            stop()
            throw CLIFailure.timedOut
        }
        if lock.withLock({ isAnswered }) {
            stop()
            return lock.withLock { result(status: 0) }
        }
        // 孙进程可能一直占着管道，所以读完输出的等待要有上限。
        _ = drained.wait(timeout: .now() + Self.drainDelay)
        return lock.withLock { result(status: process.terminationStatus) }
    }

    /// 调用时必须持有锁。
    private func result(status: Int32) -> CLIResult {
        CLIResult(
            status: status, output: String(decoding: output, as: UTF8.self),
            errorOutput: String(decoding: errorOutput, as: UTF8.self))
    }

    /// 写入标准输入。命令可能已经退出，这时写入只会失败，不能让本应用收到 SIGPIPE。
    private func send() {
        guard let input else { return }
        let handle = inputPipe.fileHandleForWriting
        _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
        try? handle.write(contentsOf: Data(input.utf8))
    }

    private func collect(_ pipe: Pipe, append: @escaping (Data) -> Void) {
        drained.enter()
        pipe.fileHandleForReading.readabilityHandler = { [lock, drained] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                drained.leave()
            } else {
                lock.withLock { append(data) }
            }
        }
    }

    private func stopCollecting() {
        outputPipe.fileHandleForReading.readabilityHandler = nil
        errorPipe.fileHandleForReading.readabilityHandler = nil
    }

    /// 先请求结束，超过宽限时间后强制结束。
    private func stop() {
        guard process.isRunning else { return }
        process.terminate()
        if exited.wait(timeout: .now() + Self.killDelay) == .timedOut {
            kill(process.processIdentifier, SIGKILL)
            _ = exited.wait(timeout: .now() + Self.killDelay)
        }
    }
}
