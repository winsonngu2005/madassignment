import { useOutletContext } from 'react-router-dom';
import type { api } from './index';
import type { sandboxApi } from './mock/mockApi';

export interface Workspace {
  api: typeof api | typeof sandboxApi;
  sandbox: boolean;
}

export function useWorkspace() {
  return useOutletContext<Workspace>();
}
