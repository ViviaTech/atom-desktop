pragma Singleton
import QtQuick
import org.kde.ksysguard.sensors as Sensors

// What KDE's sensors say of the machine, once for the whole shell: every bar's meters and the desktop's read these. Only one of each, on
// purpose: ksystemstats loses count of a program that asks for the same sensor twice (a bar on each screen), so it goes on telling after
// both have let go, and tells everything once more each time they ask again (6.8.4; tools/nested/test-rest.sh counts). And only while
// somebody asks: a slow rate doesn't stop it, only `enabled` does.
//
//   readonly property int me: Sensed.newcomer()
//   Sensed.ask(me, "machine", 1)      0: not any more, 1: every 2.5 s, 2: every second      Sensed.cpu.value
//   "machine": cpu, cpuTemp, mem, memUsed, memTotal     "network": down, up (bytes a second)     "traffic": downAll, upAll (since the start)
// Nobody is told anything while the screens are off (Shell.screensOff); it's read at once as they wake.
Item {
    id: sensed
    visible: false

    readonly property alias cpu: cpu
    readonly property alias cpuTemp: cpuTemp
    readonly property alias mem: mem
    readonly property alias memUsed: memUsed
    readonly property alias memTotal: memTotal
    readonly property alias down: down
    readonly property alias up: up
    readonly property alias downAll: downAll
    readonly property alias upAll: upAll

    readonly property var numbers: ({ last: 0 })           // (an object's: nobody's number is bound to it)
    function newcomer() { return ++sensed.numbers.last }
    property var asked: ({})            // group -> { who: how } (plain: `how` is what's bound to)
    property var how: ({ machine: 0, network: 0, traffic: 0 })
    function ask(who, group, much) {
        const of = sensed.asked[group] || (sensed.asked[group] = {})
        if ((of[who] || 0) === much) return
        if (much) of[who] = much
        else delete of[who]
        Qt.callLater(sensed.count)      // (the islands going from one screen to the next: one lets go, the other asks)
    }
    function count() {
        const next = {}
        for (const g in sensed.how) next[g] = Math.max(0, ...Object.values(sensed.asked[g] || {}))
        if (JSON.stringify(next) !== JSON.stringify(sensed.how)) sensed.how = next
    }
    readonly property bool machine: how.machine > 0 && !Shell.screensOff
    readonly property bool network: how.network > 0 && !Shell.screensOff
    readonly property bool traffic: how.traffic > 0 && !Shell.screensOff
    readonly property int machineRate: how.machine > 1 ? 1000 : 2500
    readonly property int networkRate: how.network > 1 ? 1000 : 2500

    Sensors.Sensor { id: cpu;      sensorId: "cpu/all/usage";               enabled: sensed.machine; updateRateLimit: sensed.machineRate }
    Sensors.Sensor { id: cpuTemp;  sensorId: "cpu/all/averageTemperature";  enabled: sensed.machine; updateRateLimit: sensed.machineRate }
    Sensors.Sensor { id: mem;      sensorId: "memory/physical/usedPercent"; enabled: sensed.machine; updateRateLimit: sensed.machineRate }
    Sensors.Sensor { id: memUsed;  sensorId: "memory/physical/used";        enabled: sensed.machine; updateRateLimit: sensed.machineRate }
    Sensors.Sensor { id: memTotal; sensorId: "memory/physical/total";       enabled: sensed.machine; updateRateLimit: 60000 }
    Sensors.Sensor { id: down;     sensorId: "network/all/download";        enabled: sensed.network; updateRateLimit: sensed.networkRate }
    Sensors.Sensor { id: up;       sensorId: "network/all/upload";          enabled: sensed.network; updateRateLimit: sensed.networkRate }
    Sensors.Sensor { id: downAll;  sensorId: "network/all/totalDownload";   enabled: sensed.traffic; updateRateLimit: 10000 }
    Sensors.Sensor { id: upAll;    sensorId: "network/all/totalUpload";     enabled: sensed.traffic; updateRateLimit: 10000 }
}
