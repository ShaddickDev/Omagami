import QtQuick
import QtQuick.Layouts
import "../Interaction.js" as Ix

// The folio: every page and every section on one rail. The open page's
// sections fold out beneath it, and a single accent crease slides to whatever
// is open, so there is one map of the app instead of a dock plus tabs.
// Keyboard: one Tab stop; ↑/↓ walk the rail, Return opens, the F-keys and
// Ctrl+1–4 still jump straight there.
Item {
    id: rail
    property string currentPage: ""
    property string currentSection: ""
    // [{ key, label, keys, sections: [{ key, label, description, objectName, depth, children }] }]
    // A section with children is a group heading: it opens its first child and
    // reads as current while any of them is; depth 1 rows sit in under it.
    property var pages: []
    signal pagePicked(string key)
    signal sectionPicked(string page, string key)

    // Rows are rebuilt when a page opens; the one that had keyboard focus takes it back.
    property string refocus: ""
    readonly property int pageRow: window.isCompact ? 30 : 34
    readonly property int sectionRow: window.isCompact ? 26 : 29
    readonly property int captionRow: window.isCompact ? 24 : 28

    // The rows as drawn, top to bottom: pages, and the open page's sections.
    readonly property var rows: {
        const out = []
        for (const p of pages) {
            // A caption names the group of pages under it; it is not a page.
            if (p.caption !== undefined) {
                out.push({ kind: "caption", page: "", key: "caption:" + p.caption, label: p.caption })
                continue
            }
            out.push({ kind: "page", page: p.key, key: p.key, label: p.label, keys: p.keys || "" })
            if (p.key !== currentPage)
                continue
            // A group's own rows show only while one of them is open.
            let groupOpen = false
            for (const s of (p.sections || [])) {
                const depth = s.depth || 0
                if (depth === 0)
                    groupOpen = (s.children || []).indexOf(currentSection) !== -1
                else if (!groupOpen)
                    continue
                out.push({ kind: "section", page: p.key, key: s.key, label: s.label,
                           description: s.description || "", objectName: s.objectName || "",
                           depth: depth, children: s.children || [], badge: s.badge !== undefined ? String(s.badge) : "" })
            }
        }
        return out
    }
    readonly property int activeRow: {
        let pageIndex = -1
        for (let i = 0; i < rows.length; ++i) {
            if (rows[i].kind === "page" && rows[i].key === currentPage) pageIndex = i
            if (rows[i].kind === "section" && rows[i].page === currentPage && rows[i].key === currentSection) return i
        }
        return pageIndex
    }
    function rowY(i) {
        let y = 0
        for (let k = 0; k < i && k < rows.length; ++k)
            y += rows[k].kind === "page" ? pageRow : rows[k].kind === "caption" ? captionRow : sectionRow
        return y
    }

    implicitWidth: window.isCompact ? 150 : window.isSpacious ? 186 : 166
    Accessible.role: Accessible.Tree
    Accessible.name: qsTr("Pages")

    // Test and tool handles: each page's sections as a picker-shaped object.
    Repeater {
        model: rail.pages
        delegate: Item {
            required property var modelData
            visible: false
            objectName: modelData.sectionsObjectName || ""
            readonly property var items: modelData.sections || []
            readonly property string currentId: rail.currentPage === modelData.key ? rail.currentSection : ""
        }
    }

    // The crease: one accent line that slides to whatever is open.
    Rectangle {
        id: crease
        x: window.rightToLeft ? rail.width - width : 0
        width: 2
        radius: 1
        color: theme.accent
        visible: rail.activeRow >= 0
        y: rail.rowY(rail.activeRow) + 6
        height: (rail.activeRow >= 0 && rail.rows[rail.activeRow].kind === "page" ? rail.pageRow : rail.sectionRow) - 12
        Behavior on y { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
        Behavior on height { NumberAnimation { duration: window.motion(Ix.short); easing.type: Easing.InOutCubic } }
    }

    Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right

        Repeater {
            id: rowRep
            model: rail.rows
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool isPage: modelData.kind === "page"
                readonly property bool open: rail.activeRow === index
                readonly property bool onOpenPage: isPage && modelData.key === rail.currentPage
                readonly property bool groupOpen: !isPage && (modelData.children || []).indexOf(rail.currentSection) !== -1
                    && modelData.page === rail.currentPage
                property alias pressItem: press
                objectName: modelData.objectName || ("railPage-" + modelData.key)
                width: column.width
                readonly property bool isCaption: modelData.kind === "caption"
                height: isPage ? rail.pageRow : isCaption ? rail.captionRow : rail.sectionRow
                clip: true

                // Sections fold out from under their page.
                opacity: 1
                Component.onCompleted: {
                    if (!isPage && !isCaption && window.fade(1) > 0)
                        unfold.start()
                    if (rail.refocus === modelData.kind + ":" + modelData.key) {
                        rail.refocus = ""
                        Qt.callLater(() => press.forceActiveFocus(Qt.TabFocusReason))
                    }
                }
                ParallelAnimation {
                    id: unfold
                    NumberAnimation { target: row; property: "opacity"; from: 0; to: 1; duration: window.fade(Ix.medium); easing.type: Easing.OutCubic }
                    NumberAnimation { target: rowContent; property: "y"; from: window.motion(1) > 0 ? -8 : 0; to: 0; duration: window.motion(Ix.medium); easing.type: Easing.OutCubic }
                }

                RelayLabel {
                    visible: row.isCaption
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: 16
                    anchors.bottomMargin: 5
                    text: row.modelData.label.toUpperCase()
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1.1
                    color: Qt.alpha(theme.foreground, 0.42)
                    elide: Text.ElideRight
                }

                Rectangle {
                    visible: !row.isCaption
                    // A group's rows are lit from their guide line inward.
                    readonly property int lead: (row.modelData.depth || 0) > 0 ? 32 : 6
                    anchors.fill: parent
                    anchors.leftMargin: window.rightToLeft ? 0 : lead
                    anchors.rightMargin: window.rightToLeft ? lead : 0
                    anchors.topMargin: 2
                    anchors.bottomMargin: 2
                    radius: window.uiRadius
                    color: row.open ? Qt.alpha(theme.accent, Ix.selected * 0.55)
                        : Qt.alpha(theme.foreground, press.stateLayer)
                    Behavior on color { ColorAnimation { duration: window.motion(Ix.micro); easing.type: Easing.OutCubic } }

                    Item {
                        id: rowContent
                        width: parent.width
                        height: parent.height
                        // A group's rows hang from a guide under its title.
                        Rectangle {
                            visible: (row.modelData.depth || 0) > 0
                            anchors.left: parent.left
                            anchors.leftMargin: -2
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.topMargin: -2
                            anchors.bottomMargin: -2
                            width: 1
                            color: window.hairline
                        }
                        RelayLabel {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: keyHint.left
                            anchors.leftMargin: row.isPage ? 10 : (row.modelData.depth || 0) > 0 ? 8 : 22
                            anchors.rightMargin: 6
                            text: row.modelData.label
                            font.pixelSize: row.isPage ? 13 : (row.modelData.depth || 0) > 0 ? 11.5 : 12
                            font.weight: row.open || row.onOpenPage || row.groupOpen ? Font.DemiBold : Font.Medium
                            color: row.open ? theme.accentText
                                : row.isPage || row.groupOpen ? theme.foreground : window.subtleForeground
                        }
                        RelayLabel {
                            id: keyHint
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            visible: text.length > 0
                            text: row.isPage ? (row.modelData.keys || "") : (row.modelData.badge || "")
                            font.pixelSize: 10
                            color: Qt.alpha(theme.foreground, 0.45)
                        }
                    }
                }

                Pressable {
                    id: press
                    enabled: !row.isCaption
                    name: row.modelData.label
                    description: row.modelData.description || ""
                    role: row.isPage ? Accessible.PageTab : Accessible.TreeItem
                    checkable: true
                    checked: row.open || row.onOpenPage || row.groupOpen
                    focusable: !row.isCaption && (row.open || activeFocus || (rail.activeRow < 0 && row.index === 0))
                    onActivated: {
                        if (activeFocus)
                            rail.refocus = row.modelData.kind + ":" + row.modelData.key
                        if (row.isPage)
                            rail.pagePicked(row.modelData.key)
                        else if ((row.modelData.children || []).length > 0)
                            rail.sectionPicked(row.modelData.page, row.modelData.children[0])
                        else
                            rail.sectionPicked(row.modelData.page, row.modelData.key)
                    }
                    onUnhandledKey: function(event) { rail.walk(event, row.index) }
                }
            }
        }
    }

    function walk(event, from) {
        let next = -1
        if (event.key === Qt.Key_Down) next = Math.min(rows.length - 1, from + 1)
        else if (event.key === Qt.Key_Up) next = Math.max(0, from - 1)
        else if (event.key === Qt.Key_Home) next = 0
        else if (event.key === Qt.Key_End) next = rows.length - 1
        // Captions are not stops: step past them.
        const dir = event.key === Qt.Key_Up || event.key === Qt.Key_End ? -1 : 1
        while (next >= 0 && next < rows.length && rows[next].kind === "caption")
            next += dir
        if (next >= rows.length) next = -1
        if (next < 0 || next === from)
            return
        event.accepted = true
        const target = rowRep.itemAt(next)
        if (target)
            target.pressItem.forceActiveFocus(Qt.TabFocusReason)
    }
}
