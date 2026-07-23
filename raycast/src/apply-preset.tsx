import { Action, ActionPanel, List, closeMainWindow, showHUD, showToast, Toast } from "@raycast/api";
import { execFile } from "child_process";
import { useEffect, useState } from "react";
import { promisify } from "util";

const run = promisify(execFile);
const QUAY = "/Applications/Quay.app/Contents/MacOS/Quay";

interface Preset {
  name: string;
  detail: string;
}

// `Quay --list` prints lines like:  Deep Work  (7 apps, 1 folders)  ⌃⌥⌘1
function parsePresets(stdout: string): Preset[] {
  return stdout
    .split("\n")
    .map((line) => line.trimEnd())
    .filter(Boolean)
    .map((line) => {
      const m = line.match(/^(.*?)\s{2}\((.*)\)(.*)$/);
      return m
        ? { name: m[1], detail: `${m[2]}${m[3] ? ` · ${m[3].trim()}` : ""}` }
        : { name: line, detail: "" };
    });
}

export default function ApplyPreset() {
  const [presets, setPresets] = useState<Preset[]>();
  const [error, setError] = useState<string>();

  useEffect(() => {
    run(QUAY, ["--list"])
      .then(({ stdout }) => setPresets(parsePresets(stdout)))
      .catch(() => setError("Couldn't run Quay — is it installed in /Applications?"));
  }, []);

  async function apply(name: string) {
    try {
      await run(QUAY, ["--apply", name]);
      await closeMainWindow();
      await showHUD(`Dock → ${name}`);
    } catch {
      await showToast({ style: Toast.Style.Failure, title: `Couldn't apply “${name}”` });
    }
  }

  return (
    <List isLoading={presets === undefined && !error} searchBarPlaceholder="Apply Dock preset…">
      {error ? (
        <List.EmptyView title={error} />
      ) : (
        presets?.map((preset) => (
          <List.Item
            key={preset.name}
            title={preset.name}
            subtitle={preset.detail}
            icon="icon.png"
            actions={
              <ActionPanel>
                <Action title="Apply" onAction={() => apply(preset.name)} />
              </ActionPanel>
            }
          />
        ))
      )}
    </List>
  );
}
