/** 当前打开的弹层（同一时刻最多一个）：系统返回键、换页时由 main.ts 统一收起 */
let closeCurrent: (() => void) | null = null;

export function setOverlay(close: () => void): void {
  closeCurrent = close;
}

/** 弹层自己收完后注销；已经换成别的弹层就不动 */
export function clearOverlay(close: () => void): void {
  if (closeCurrent === close) closeCurrent = null;
}

/** 有弹层就收起并返回 true */
export function closeOverlay(): boolean {
  if (!closeCurrent) return false;
  const close = closeCurrent;
  closeCurrent = null;
  close();
  return true;
}
