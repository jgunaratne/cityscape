// Independent per-origin browser credential. Do not include it in exported
// cities, room invites, URLs, the on-screen approval code, or model prompts.
const key = 'cityscape.browser.v1';
export function browserProof(): string {
  try {
    let proof = localStorage.getItem(key);
    if (!proof || !/^[a-f0-9]{64}$/.test(proof)) {
      proof = Array.from(crypto.getRandomValues(new Uint8Array(32)), (n) =>
        n.toString(16).padStart(2, '0'),
      ).join('');
      localStorage.setItem(key, proof);
    }
    return proof;
  } catch {
    return '';
  }
}

export function approvalNotice(element: HTMLElement, id: unknown): void {
  element.hidden = false;
  element.replaceChildren();
  if (typeof id !== 'string' || !/^[0-9a-f]{24}$/.test(id)) {
    element.textContent = 'Allow browser storage and check the game server’s Gemini settings.';
    return;
  }
  const text = document.createElement('p');
  text.textContent =
    'One-time setup: on the server, run this in the cityscape folder. Then try again. Only approve your own browser.';
  const command = document.createElement('code');
  command.id = 'approvalCommand';
  command.textContent = `npm run approve-device -- ${id}`;
  command.tabIndex = 0;
  element.append(text, command);
}
