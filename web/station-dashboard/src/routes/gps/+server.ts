import { mode } from '../../lib/server/backend';
import { receiverStream } from '../../lib/server/stream';

export const { get: GET } = receiverStream('gps', mode === 'live' || mode === 'project');
