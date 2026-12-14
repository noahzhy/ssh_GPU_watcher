import Foundation
import Combine

final class SSHCollector: ObservableObject {
    @Published var sample: Sample?
    @Published var status = "未连接 · 在设置中选择 ~/.ssh/config 主机"
    @Published var cpuHistory: [Double] = []
    @Published var gpuHistory: [Int: [Double]] = [:]
    @Published var hostName = "未连接"

    var host: SSHHost? {
        didSet {
            hostName = host?.alias ?? "未连接"
            guard oldValue?.target != host?.target else { return }
            reset()
            start()
        }
    }

    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.local.sshmeter.poll", qos: .utility)
    private var busy = false

    private let remote = """
    LC_ALL=C
    read -r lbl u1 n1 s1 i1 w1 q1 sq1 st1 g1 g2 < /proc/stat
    a1=$((u1+n1+s1+i1+w1+q1+sq1+st1)); d1=$((i1+w1))
    sleep 0.25
    read -r lbl u2 n2 s2 i2 w2 q2 sq2 st2 g3 g4 < /proc/stat
    a2=$((u2+n2+s2+i2+w2+q2+sq2+st2)); d2=$((i2+w2))
    da=$((a2-a1)); dd=$((d2-d1))
    if [ "$da" -gt 0 ]; then cpu=$(( (da-dd)*100/da )); else cpu=0; fi
    if [ "$cpu" -lt 0 ]; then cpu=0; fi
    if [ "$cpu" -gt 100 ]; then cpu=100; fi
    printf 'CPU|%s\\n' "$cpu"
    mt=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
    ma=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)
    if [ -z "$ma" ] || [ "$ma" = "0" ]; then ma=$(awk '/^MemFree:/{print $2}' /proc/meminfo); fi
    if [ -n "$mt" ] && [ "$mt" -gt 0 ] 2>/dev/null; then
      usedkb=$((mt-ma)); mu=$((usedkb/1024)); mtmb=$((mt/1024))
      printf 'MEM|%s|%s\\n' "$mu" "$mtmb"
    fi
    if command -v nvidia-smi >/dev/null 2>&1; then
      nvidia-smi --query-gpu=index,name,utilization.gpu,temperature.gpu,memory.used,memory.total --format=csv,noheader,nounits 2>/dev/null | while IFS=, read -r idx nm ut tp mu mt; do
        printf 'GPU|%s|%s|%s|%s|%s|%s\\n' "$idx" "$nm" "$ut" "$tp" "$mu" "$mt"
      done
    fi
    printf 'END\\n'
    """

    deinit { stop() }

    private func reset() {
        let alias = host?.alias ?? "未连接"
        DispatchQueue.main.async { [weak self] in
            self?.sample = nil
            self?.cpuHistory = []
            self?.gpuHistory = [:]
            self?.status = "正在连接 · \(alias)"
        }
    }

    private func start() {
        stop()
        guard host != nil else {
            publish("未连接 · 在设置中选择 ~/.ssh/config 主机", target: nil)
            return
        }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: .seconds(1))
        t.setEventHandler { [weak self] in self?.poll() }
        t.resume()
        timer = t
    }

    private func stop() {
        timer?.cancel()
        timer = nil
    }

    private func poll() {
        guard !busy, let h = host else { return }
        busy = true
        defer { busy = false }
        // 记录本次采样所属目标；切换设备后旧结果晚到时直接丢弃
        let target = h.target

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        var args = [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=5",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "ServerAliveInterval=5",
            "-o", "ServerAliveCountMax=1"
        ]
        // config 主机只传别名，User / Port / IdentityFile / ProxyJump 等全部由 ~/.ssh/config 决定
        if !h.fromConfig {
            if h.port != 22 { args += ["-p", String(h.port)] }
            if !h.identityFile.isEmpty {
                args += ["-i", (h.identityFile as NSString).expandingTildeInPath]
            }
        }
        args += [h.target, remote]
        process.arguments = args

        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err

        let watchdog = DispatchSource.makeTimerSource(queue: queue)
        watchdog.schedule(deadline: .now() + 12)
        watchdog.setEventHandler { if process.isRunning { process.terminate() } }
        watchdog.resume()

        do {
            try process.run()
        } catch {
            watchdog.cancel()
            publish("启动 ssh 失败: \(error.localizedDescription)", target: target)
            return
        }

        let data = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()

        guard process.terminationStatus == 0 else {
            let msg = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "ssh 退出码 \(process.terminationStatus)"
            publish(String(msg.prefix(180)), target: target)
            return
        }

        let text = String(data: data, encoding: .utf8) ?? ""
        let parsed = parse(text)
        guard parsed.cpu != nil || !parsed.gpus.isEmpty else {
            publish("未解析到指标，请确认远程可读 /proc/meminfo", target: target)
            return
        }

        let s = Sample(
            time: Date(),
            cpu: parsed.cpu ?? 0,
            memUsedMB: parsed.memUsed ?? 0,
            memTotalMB: parsed.memTotal ?? 0,
            gpus: parsed.gpus
        )

        DispatchQueue.main.async { [weak self] in
            guard let self, self.host?.target == target else { return }
            self.sample = s
            self.status = "已连接 · \(h.alias)"
            self.cpuHistory.append(s.cpu)
            if self.cpuHistory.count > 60 { self.cpuHistory.removeFirst(self.cpuHistory.count - 60) }
            // 以本次采样为准重建历史键集合：多出的旧卡号立即消失，状态栏栏数随之更新
            var histories = self.gpuHistory
            let indices = Set(s.gpus.map { $0.index })
            histories = histories.filter { indices.contains($0.key) }
            for g in s.gpus {
                var arr = histories[g.index] ?? []
                arr.append(g.utilization)
                if arr.count > 60 { arr.removeFirst(arr.count - 60) }
                histories[g.index] = arr
            }
            self.gpuHistory = histories
        }
    }

    private func publish(_ message: String, target: String?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.host?.target == target else { return }
            self.status = "连接失败: \(message)"
        }
    }

    private func parse(_ text: String) -> (cpu: Double?, memUsed: Double?, memTotal: Double?, gpus: [GPUMetric]) {
        var cpu: Double?
        var memUsed: Double?
        var memTotal: Double?
        var gpus: [GPUMetric] = []

        for raw in text.split(separator: "\n") {
            let parts = raw.split(separator: "|", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
            guard let key = parts.first else { continue }
            switch key {
            case "CPU":
                if parts.count > 1 { cpu = Double(parts[1]) }
            case "MEM":
                if parts.count > 2 {
                    memUsed = Double(parts[1])
                    memTotal = Double(parts[2])
                }
            case "GPU":
                if parts.count > 6 {
                    gpus.append(GPUMetric(
                        index: Int(parts[1]) ?? gpus.count,
                        name: parts[2],
                        utilization: Double(parts[3]) ?? 0,
                        temperature: Double(parts[4]) ?? 0,
                        memoryUsedMB: Double(parts[5]) ?? 0,
                        memoryTotalMB: Double(parts[6]) ?? 0
                    ))
                }
            default:
                break
            }
        }
        return (cpu, memUsed, memTotal, gpus)
    }
}
