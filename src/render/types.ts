import type * as T from 'three';

export interface RecipePitch {
  axis: T.Vector3;
  angle: number;
  x: number;
  y: number;
  z: number;
}

/** Structural interface implemented by `Recipe` and lightweight test recorders. */
export interface RecipeBuilder {
  lift?: number;
  pitch?: RecipePitch | null;
  add(
    shape: string,
    x: number,
    y: number,
    z: number,
    w: number,
    h: number,
    d: number,
    color: number | string,
    angle?: number,
    rotation?: T.Quaternion | null,
  ): void;
  box(
    x: number,
    y: number,
    z: number,
    w: number,
    h: number,
    d: number,
    color: number | string,
    angle?: number,
    rotation?: T.Quaternion | null,
  ): void;
  rod(a: T.Vector3, b: T.Vector3, diameter: number, color: number | string): void;
}

export type TreeFn = (
  b: RecipeBuilder,
  x: number,
  z: number,
  s: number,
  r: number,
  lod: number,
) => void;
