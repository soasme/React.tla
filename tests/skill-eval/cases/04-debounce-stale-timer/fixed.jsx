import { useEffect, useState } from 'react';

export function DraftEditor({ saveDraft }) {
  const [draft, setDraft] = useState(1);

  useEffect(() => {
    const id = setTimeout(() => saveDraft(draft), 100);
    return () => clearTimeout(id);
  }, [draft]);

  return (
    <div>
      <span>{draft}</span>
      <button onClick={() => setDraft((d) => d + 1)}>edit</button>
    </div>
  );
}
