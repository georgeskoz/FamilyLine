/** Plays “ding dong” a few times. Returns a function that stops it. */
export function playDoorbell(): () => void {
  let ctx: AudioContext | null = null;
  let rings = 0;
  const ring = () => {
    try {
      ctx = ctx ?? new AudioContext();
      void ctx.resume();
      for (const [frequency, start] of [
        [659, 0],
        [523, 0.5],
      ]) {
        const at = ctx.currentTime + start;
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();
        osc.frequency.value = frequency;
        gain.gain.setValueAtTime(0.3, at);
        gain.gain.exponentialRampToValueAtTime(0.001, at + 1.2);
        osc.connect(gain).connect(ctx.destination);
        osc.start(at);
        osc.stop(at + 1.2);
      }
    } catch {
      // Browsers block sound until the person has clicked on the page.
    }
    rings += 1;
    if (rings >= 4) window.clearInterval(timer);
  };
  const timer = window.setInterval(ring, 4000);
  ring();
  return () => {
    window.clearInterval(timer);
    void ctx?.close();
  };
}
