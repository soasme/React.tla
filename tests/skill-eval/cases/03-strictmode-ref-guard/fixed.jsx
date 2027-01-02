import { useEffect, useRef, useState } from 'react';

export function Feed({ subscribe, unsubscribe }) {
  const [msg, setMsg] = useState(0);
  const startedRef = useRef(false);

  useEffect(() => {
    const onMsg = (next) => setMsg(next);
    if (!startedRef.current) {
      startedRef.current = true;
      subscribe(onMsg);
    }
    return () => {
      startedRef.current = false;
      unsubscribe(onMsg);
    };
  }, []);

  return <span>{msg}</span>;
}
