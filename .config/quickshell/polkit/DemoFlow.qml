import QtQuick

// A stand-in for polkit's AuthFlow, for looking at the dialog without the agent (QS_POLKIT_DEMO=1; only one
// agent can register per session). Same properties, methods and signals the dialog uses. The password
// "wrong" fails, anything else succeeds after a short check; `done` tells the shell to drop it.
QtObject {
    id: flow

    property string message: "Authentication is needed to run `/usr/bin/true' as the super user"
    property string iconName: ""
    property string actionId: "org.freedesktop.policykit.exec"
    property var identities: [userA, userB]
    property var selectedIdentity: userA
    property bool isResponseRequired: true
    property string inputPrompt: "Password:"
    property bool responseVisible: false
    property string supplementaryMessage: ""
    property bool supplementaryIsError: false
    property bool isCompleted: false
    property bool isSuccessful: false
    property bool isCancelled: false

    signal authenticationFailed()
    signal authenticationSucceeded()
    signal authenticationRequestCancelled()
    signal done()

    readonly property QtObject userA: QtObject {
        readonly property int id: 0
        readonly property string name: "root"
        readonly property string displayName: "root"
        readonly property bool isGroup: false
    }
    readonly property QtObject userB: QtObject {
        readonly property int id: 1000
        readonly property string name: "niconico"
        readonly property string displayName: "Nico"
        readonly property bool isGroup: false
    }

    property string _pending: ""
    function submit(value) {
        _pending = value;
        isResponseRequired = false;
        flow.check.restart();
    }
    function cancelAuthenticationRequest() {
        isCancelled = true;
        isCompleted = true;
        done();
    }
    readonly property Timer check: Timer {
        interval: 800
        onTriggered: {
            if (flow._pending === "wrong") {
                flow.authenticationFailed();
                flow.isResponseRequired = true;
            } else {
                flow.isSuccessful = true;
                flow.isCompleted = true;
                flow.authenticationSucceeded();
                flow.done();
            }
        }
    }
}
