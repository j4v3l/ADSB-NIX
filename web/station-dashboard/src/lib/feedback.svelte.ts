import { createContext } from 'svelte';

export type Tone = 'success' | 'info' | 'error';
type Notice = { id: number; text: string; tone: Tone; time: number; repeats: number };

export class Feedback {
  recent = $state<Notice[]>([]);
  visible = $state<Notice[]>([]);
  quiet = $state(false);
  private next = 0;
  private channel?: BroadcastChannel;

  // Never persist or broadcast message text. Other tabs for this account only
  // receive the clear action. Sign-out and role changes clear just this tab.
  connect(account: string) {
    if (typeof BroadcastChannel === 'undefined') return;
    let channel: BroadcastChannel;
    try {
      channel = new BroadcastChannel('adsb-dashboard-notices-' + account);
    } catch {
      return;
    }
    this.channel = channel;
    channel.onmessage = (event) => {
      if (event.data === 'clear') this.clear();
    };
    return () => {
      channel.close();
      this.channel = undefined;
    };
  }
  show(text: string, tone: Tone = 'success') {
    if (!text) return;
    const previous = this.recent[0];
    const repeat = previous?.text === text && previous.tone === tone;
    const item = {
      id: ++this.next,
      text,
      tone,
      time: Date.now(),
      repeats: repeat ? previous.repeats + 1 : 1,
    };
    this.recent = [item, ...(repeat ? this.recent.slice(1) : this.recent)].slice(0, 15);
    if (!this.quiet || tone === 'error') {
      this.visible = [...this.visible.filter((n) => n.text !== text), item].slice(-2);
    }
  }
  dismiss(id: number) {
    this.visible = this.visible.filter((n) => n.id !== id);
  }
  remove(id: number) {
    this.dismiss(id);
    this.recent = this.recent.filter((n) => n.id !== id);
  }
  clear() {
    this.visible = [];
    this.recent = [];
  }
  clearAll() {
    this.clear();
    this.channel?.postMessage('clear');
  }
  applyQuiet(value: boolean) {
    this.quiet = value;
    if (value) this.visible = this.visible.filter((n) => n.tone === 'error');
  }
  setQuiet(value: boolean) {
    this.applyQuiet(value);
    try {
      localStorage.setItem('adsb-quiet', String(value));
    } catch {
      this.show('This preference will reset when you close the tab.', 'error');
    }
  }
}

export const [getFeedback, setFeedback] = createContext<Feedback>();
