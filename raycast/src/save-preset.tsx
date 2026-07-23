import { Action, ActionPanel, Form, closeMainWindow, showHUD, showToast, Toast } from "@raycast/api";
import { execFile } from "child_process";
import { promisify } from "util";

const run = promisify(execFile);
const QUAY = "/Applications/Quay.app/Contents/MacOS/Quay";

export default function SavePreset() {
  async function submit(values: { name: string }) {
    const name = values.name.trim();
    if (!name) {
      await showToast({ style: Toast.Style.Failure, title: "Give the preset a name" });
      return;
    }
    try {
      await run(QUAY, ["--save", name]);
      await closeMainWindow();
      await showHUD(`Saved “${name}”`);
    } catch {
      await showToast({ style: Toast.Style.Failure, title: "Couldn't save — is Quay installed?" });
    }
  }

  return (
    <Form
      actions={
        <ActionPanel>
          <Action.SubmitForm title="Save Current Dock" onSubmit={submit} />
        </ActionPanel>
      }
    >
      <Form.TextField id="name" title="Preset Name" placeholder="e.g. Deep Work, Design, Demo" />
      <Form.Description text="Snapshots the current Dock layout (apps, folders, spacers) into a new Quay preset." />
    </Form>
  );
}
