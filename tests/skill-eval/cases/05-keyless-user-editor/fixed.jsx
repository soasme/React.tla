import { useState } from 'react';

function ProfileEditor({ userId }) {
  const [note] = useState(userId);
  return <span>{note}</span>;
}

export function ProfilePage() {
  const [userId, setUserId] = useState(1);

  return (
    <div>
      <ProfileEditor key={userId} userId={userId} />
      <button onClick={() => setUserId(userId === 1 ? 2 : 1)}>switch</button>
    </div>
  );
}
