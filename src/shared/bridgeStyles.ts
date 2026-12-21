// Numeric IDs are part of city saves and player construction messages.
export const BRIDGE_STYLES = [
  'Auto',
  'Beam',
  'Golden Gate',
  'Cable-stayed',
  'Arch',
  'Truss',
] as const;
export type BridgeStyle = (typeof BRIDGE_STYLES)[number];
export const isBridgeTool = (tool: number): boolean =>
  [1, 12, 13, 14, 15, 17, 36, 46, 47, 62].includes(tool);
