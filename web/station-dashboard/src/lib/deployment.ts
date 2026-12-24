import type { Job } from './model';

export type Review = 'review' | 'restore' | 'job';
export type DeploymentAction = 'undo' | 'test' | 'confirm' | 'cancel';

export const titles: Record<string, string> = {
  building: 'Building configuration',
  ready: 'Ready to test',
  activating: 'Starting the test',
  testing: 'Temporary configuration active',
  confirming: 'Saving the configuration',
  reverting: 'Rolling back',
  failed: 'Deployment failed',
};

export function running(job?: Job) {
  return !!job && job.stage !== 'failed' && Object.hasOwn(titles, job.stage);
}

export function remaining(job: Job, now: number) {
  const seconds = Math.max(0, Math.ceil(((job.deadline || 0) - now) / 1000));
  return Math.floor(seconds / 60) + ':' + String(seconds % 60).padStart(2, '0');
}
