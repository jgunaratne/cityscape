import type { GrowthIssue } from './capacity.ts';

export type PlanSource = 'gemini' | 'local' | 'fallback' | 'template';
export type PilotMode = 'local' | 'gemini';

export interface PlanAction {
  tool: number;
  indices: number[];
}

export interface DistrictBuildPlan {
  actions: PlanAction[];
  anchors: number[];
  cost: number;
  reserve: number;
  recovery?: GrowthIssue;
  priorPower?: number;
  priorWater?: number;
}

export interface DistrictPlan extends DistrictBuildPlan {
  id?: string;
  name: string;
  center: [number, number];
  blocks: number;
  source?: PlanSource;
  reason?: string;
  residents?: number;
  jobs?: number;
  summary?: string;
  score?: number;
  addedPower?: number;
  addedWater?: number;
  error?: string;
}

export interface PlanStroke {
  tool: number;
  indices: number[];
  label?: string;
  index?: number;
  total?: number;
  expectedCost?: number;
  connectAnchors?: number[];
  anchorLayer?: string;
  requireConnected?: boolean;
  onViaduct?: boolean;
  onRail?: boolean;
  upgradeRail?: boolean;
  allowCrossing?: boolean;
}

export interface PilotReport {
  month: number;
  pop: number;
  funds: number;
  actions: string[];
  turns: number;
  months: number;
  growth: number;
  balance: number;
}

export interface PilotStatus {
  mode: PilotMode;
  limit: number | null;
  turns: number;
  paused: string;
  report: PilotReport | null;
  geminiCalls: number;
  serverNow: number;
  nextAt: number | null;
  scheduledAt?: number;
  canResume: boolean;
  planning: boolean;
  stroke?: PlanStroke | null;
  site?: number;
  save?: string;
  speed?: number;
}

export interface RoomPlayer {
  id: string;
  name: string;
}

export interface RoomState {
  op?: 'state';
  save: string;
  code: string;
  you: string;
  leader: string;
  players: RoomPlayer[];
  speed: number;
  progress: number;
  bot: boolean;
  gemini: boolean;
  activity: string;
  soundTool?: number;
}
