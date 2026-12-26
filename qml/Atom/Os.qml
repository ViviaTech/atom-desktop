pragma Singleton
import QtQuick

// The system Atom runs on, as it calls itself (/etc/os-release): its name ("CachyOS") and its logo in the icon theme.
QtObject {
    id: os
    property string name: "Your system's"
    property string logo: "start-here"
    Component.onCompleted: {
        const x = new XMLHttpRequest()
        x.onreadystatechange = () => {
            if (x.readyState !== XMLHttpRequest.DONE) return
            const said = k => { const m = new RegExp("^" + k + "=[\"']?([^\"'\\n]*)", "m").exec(x.responseText || ""); return m ? m[1] : "" }
            os.name = said("PRETTY_NAME").replace(/ Linux$/, "").replace(/ \(.*\)$/, "") || said("NAME") || os.name
            os.logo = said("LOGO") || said("ID") || os.logo
        }
        x.open("GET", "file:///etc/os-release")
        x.send()
    }
}
