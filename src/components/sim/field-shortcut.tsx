import { Icon, type IconName } from '@/components/players/profile-icons';
import s from './field-shortcut.module.css';

export function FieldShortcut({ hotkey, label, icon, onClick }: {
  hotkey: string;
  label: string;
  icon: IconName;
  onClick: () => void;
}) {
  return <button className={s.button} type="button" aria-haspopup="dialog" aria-keyshortcuts={hotkey} onClick={onClick}>
    <Icon name={icon} size={16} />
    {label}
    <kbd>{hotkey}</kbd>
  </button>;
}
