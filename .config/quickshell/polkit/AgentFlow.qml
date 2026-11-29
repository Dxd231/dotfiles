import QtQuick

// One polkit request from polkit/agent.py, with the same face as Quickshell's AuthFlow (and DemoFlow) so
// AuthDialog doesn't care where it came from. The shell feeds it the agent's events (`take`); its methods
// write the answers back through `send`.
QtObject {
    id: flow

    property var send: null // function(obj): one JSON line to the agent

    property string cookie: ""
    property string message: ""
    property string iconName: ""
    property string actionId: ""
    property var details: ({})
    property var identities: []
    property var selectedIdentity: null
    property bool isResponseRequired: false
    property string inputPrompt: ""
    property bool responseVisible: false
    property string supplementaryMessage: ""
    property bool supplementaryIsError: false
    property bool isCompleted: false
    property bool isSuccessful: false
    property bool isCancelled: false

    signal authenticationFailed()
    signal authenticationSucceeded()
    signal authenticationRequestCancelled()

    // the agent's "begin" event
    function init(ev) {
        cookie = ev.cookie;
        message = ev.message || "";
        iconName = ev.icon || "";
        actionId = ev.action || "";
        details = ev.details || {};
        identities = (ev.identities || []).map(i => ({ key: i.key, name: i.name, displayName: i.display, isGroup: i.group }));
        _quiet = true;
        selectedIdentity = identities.find(i => i.key === ev.selected) || identities[0] || null;
        _quiet = false;
    }
    // every later event for this cookie
    function take(ev) {
        switch (ev.ev) {
        case "request":
            inputPrompt = ev.prompt || "";
            responseVisible = !!ev.echo;
            isResponseRequired = true;
            break;
        case "info":
        case "error":
            supplementaryMessage = ev.text || "";
            supplementaryIsError = ev.ev === "error";
            break;
        case "failed":
            isResponseRequired = false;
            authenticationFailed();
            break;
        case "done":
            isResponseRequired = false;
            isSuccessful = !!ev.ok;
            isCancelled = !ev.ok;
            isCompleted = true;
            if (ev.ok)
                authenticationSucceeded();
            break;
        }
    }

    function submit(value) {
        isResponseRequired = false;
        supplementaryMessage = "";
        send({ op: "respond", cookie: cookie, text: value });
    }
    function cancelAuthenticationRequest() {
        send({ op: "cancel", cookie: cookie });
    }

    property bool _quiet: false
    onSelectedIdentityChanged: {
        if (_quiet || !selectedIdentity)
            return;
        isResponseRequired = false;
        supplementaryMessage = "";
        send({ op: "identity", cookie: cookie, key: selectedIdentity.key });
    }
}
