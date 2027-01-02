import { useSyncExternalStore } from 'react';

export function PriceTag({ store }) {
  const price = useSyncExternalStore(store.subscribe, store.get);
  return <span>{price}</span>;
}
