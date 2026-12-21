import { BRIDGE_STYLES } from '../shared/bridgeStyles.ts';

// Cross-sections double as a key to the shapes at map scale.
const shapes = [
  ['#bdd1e5', 'M8 28h80 M16 28v10 M38 28v10 M60 28v10 M82 28v10 M37 13h22m-6-6 6 6-6 6'],
  ['#dce4f1', 'M8 25h80 M8 29h80 M26 29v9 M46 29v9 M66 29v9'],
  [
    '#ff7553',
    'M8 29H88 M25 6v32 M71 6v32 M8 29 25 8 Q48 41 71 8 L88 29 M36 21v8 M47 25v4 M60 21v8',
  ],
  ['#fbe1ad', 'M8 29h80 M48 5v33 M10 29 48 6 86 29 M22 29 48 10 74 29 M35 29 48 14 61 29'],
  ['#63dec9', 'M8 29h80 M12 29Q48 -10 84 29 M25 18v11 M37 12v17 M48 10v19 M59 12v17 M71 18v11'],
  ['#80c7f2', 'M8 29h80L75 14H21L8 29 M21 14 34 29 48 14 62 29 75 14 M14 29v9 M82 29v9'],
];
function bridgeIcon(style: number): string {
  const [color, path] = shapes[style];
  return `<svg aria-hidden="true" viewBox="0 0 96 44" fill="none" stroke-width="2.6" stroke-linejoin="round" stroke-linecap="round"><path stroke="#69c9ff" stroke-dasharray="7 6" d="M4 37h88"/><path stroke="${color}" d="${path}"/></svg>`;
}
export function bridgeButton(style: number): string {
  return `<button id="bridgePicker" aria-label="Bridge style: ${BRIDGE_STYLES[style]}" aria-haspopup="dialog">${bridgeIcon(style)}<span>Bridge · ${BRIDGE_STYLES[style]}</span><span aria-hidden="true">▾</span></button>`;
}
export function bridgePanel(selected: number): [string, string] {
  return [
    'Bridge style',
    `<p>Pick a design, then drag across water. Use a straight crossing to see the full span.</p>
    <div class="bridge-options" role="group" aria-label="Bridge style">${BRIDGE_STYLES.map((label, id) => `<button data-bridge="${id}" aria-pressed="${id === selected}">${bridgeIcon(id)}${label}</button>`).join('')}</div>
    <p>Styles cost the same. To change an existing bridge for free, pick a design and trace it with the same tool. Auto keeps existing styles.</p>`,
  ];
}
