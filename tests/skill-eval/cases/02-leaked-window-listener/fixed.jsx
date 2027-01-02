import { useEffect, useState } from 'react';

export function PingCounter() {
  const [channel, setChannel] = useState(1);
  const [hits, setHits] = useState(0);

  useEffect(() => {
    const onPing = () => setHits((h) => h + 1);
    window.addEventListener('ping', onPing);
    return () => window.removeEventListener('ping', onPing);
  }, [channel]);

  return (
    <div>
      <span>{hits}</span>
      <button onClick={() => setChannel((c) => c + 1)}>switch</button>
    </div>
  );
}
