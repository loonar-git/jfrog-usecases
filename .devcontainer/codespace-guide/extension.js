// The Markdown preview starts at the topmost line of the last text editor of the same file.
// Reveal the target heading in a text editor before reopening the guide as a preview.
"use strict";

const vscode = require("vscode");
const { nextStep } = require("./progress");

const GUIDE = "docs/preparar-maquina.md";
const PREVIEW_EDITOR = "vscode.markdown.preview.editor";

let log;

async function activate(context) {
  log = vscode.window.createOutputChannel("pyapp guide", { log: true });
  context.subscriptions.push(
    log,
    vscode.commands.registerCommand("pyappGuide.open", () => openGuide()),
  );

  const mode = vscode.workspace.getConfiguration("pyappGuide").get("openOnStartup", "codespaces");
  const inCodespaces = process.env.CODESPACES === "true";
  log.info(`mode=${mode} codespaces=${inCodespaces} workspaceFile=${vscode.workspace.workspaceFile ?? "-"}`);
  if (mode === "never" || (mode === "codespaces" && !inCodespaces)) return;
  if (await autoOpenWillReload()) {
    log.info("Auto-Open Workspace will reopen this window as the .code-workspace; waiting for it");
    return;
  }
  await openGuide();
}

// zoma.vscode-auto-open-workspace reloads a plain folder window into the single .code-workspace.
async function autoOpenWillReload() {
  if (vscode.workspace.workspaceFile) return false;
  if (!vscode.extensions.getExtension("zoma.vscode-auto-open-workspace")) return false;
  const settings = vscode.workspace.getConfiguration("autoOpenWorkspace");
  if (!settings.get("enableAutoOpenIfSingleWorkspace") && !settings.get("enableAutoOpenAlwaysFirst")) return false;
  const files = await vscode.workspace.findFiles("*.code-workspace", null, 2);
  return files.length === 1 || (files.length > 1 && settings.get("enableAutoOpenAlwaysFirst"));
}

async function openGuide() {
  const folder = vscode.workspace.workspaceFolders?.[0];
  if (!folder) return false;
  const uri = vscode.Uri.joinPath(folder.uri, GUIDE);
  try {
    const doc = await vscode.workspace.openTextDocument(uri);
    const { step, heading, missing } = nextStep(folder.uri.fsPath);
    log.info(`next step: ${step}${missing.length ? ` (empty in .env: ${missing.join(", ")})` : ""}`);
    let line = 0;
    while (line < doc.lineCount && !heading.test(doc.lineAt(line).text)) line++;
    if (line === doc.lineCount) throw new Error(`Missing guide heading for step: ${step}`);

    // The markdown extension must be listening to scroll events before the text editor scrolls.
    await vscode.extensions.getExtension("vscode.markdown-language-features")?.activate();

    // An open preview would only be focused, keeping its old position.
    await vscode.window.tabGroups.close(findPreviewTabs(uri));
    const hadTextTab = findTextTabs(uri).length > 0;
    const range = new vscode.Range(line, 0, line, 0);
    const editor = await vscode.window.showTextDocument(doc, { selection: range, preview: false });
    await scrollToTop(editor, range);

    await vscode.commands.executeCommand("vscode.openWith", uri, PREVIEW_EDITOR, {
      viewColumn: editor.viewColumn,
      preview: false,
    });
    if (!hadTextTab) await vscode.window.tabGroups.close(findTextTabs(uri));
    log.info(`opened ${GUIDE} preview at line ${line + 1}`);
    return true;
  } catch (err) {
    log.error(`could not open ${GUIDE}: ${err}`);
    return false;
  }
}

// revealRange(AtTop) leaves room for sticky scroll, so the remaining lines are scrolled one by one
// until the heading is the topmost line, which is what the preview uses as its start.
async function scrollToTop(editor, range) {
  const line = range.start.line;
  let changed = nextVisibleRanges(editor);
  editor.revealRange(range, vscode.TextEditorRevealType.AtTop);
  await changed;
  for (let i = 0; i < 5; i++) {
    const top = editor.visibleRanges[0]?.start.line ?? line;
    if (top === line) break;
    changed = nextVisibleRanges(editor);
    await vscode.commands.executeCommand("editorScroll", {
      to: top < line ? "down" : "up",
      by: "line",
      value: Math.abs(line - top),
    });
    // No change means the end of the file was reached.
    if (!(await changed)) break;
  }
  // Lets the markdown extension record the topmost line from the same event.
  await new Promise((resolve) => setTimeout(resolve, 100));
  log.info(`text editor top line: ${(editor.visibleRanges[0]?.start.line ?? -1) + 1}`);
}

function nextVisibleRanges(editor, timeoutMs = 1000) {
  return new Promise((resolve) => {
    const finish = (changed) => {
      sub.dispose();
      clearTimeout(timer);
      resolve(changed);
    };
    const sub = vscode.window.onDidChangeTextEditorVisibleRanges((e) => {
      if (e.textEditor === editor) finish(true);
    });
    const timer = setTimeout(() => finish(false), timeoutMs);
  });
}

function findTextTabs(uri) {
  return vscode.window.tabGroups.all
    .flatMap((group) => group.tabs)
    .filter((tab) => tab.input instanceof vscode.TabInputText && tab.input.uri.toString() === uri.toString());
}

function findPreviewTabs(uri) {
  return vscode.window.tabGroups.all
    .flatMap((group) => group.tabs)
    .filter(
      (tab) =>
        tab.input instanceof vscode.TabInputCustom &&
        tab.input.viewType === PREVIEW_EDITOR &&
        tab.input.uri.toString() === uri.toString(),
    );
}

function deactivate() {}

module.exports = { activate, deactivate };
