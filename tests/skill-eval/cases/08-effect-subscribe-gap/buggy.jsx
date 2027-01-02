import { useEffect, useState } from 'react';

export function PriceTag({ store }) {
  const [price, setPrice] = useState(() => store.get());

  useEffect(() => {
    return store.subscribe(() => setPrice(store.get()));
  }, [store]);

  return <span>{price}</span>;
}
