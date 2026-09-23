import { ButtonHTMLAttributes } from 'react';

type Variant = 'navy' | 'gold' | 'blue' | 'ghost';

const VARIANTS: Record<Variant, string> = {
  navy: 'bg-navy text-white hover:bg-navy-d',
  gold: 'bg-gold text-navy-d hover:bg-gold-d',
  blue: 'bg-blue text-white hover:brightness-95',
  ghost: 'bg-transparent border-[1.5px] border-line text-navy hover:bg-bg',
};

interface ButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: Variant;
  small?: boolean;
}

export function Button({ variant = 'navy', small, className = '', ...props }: ButtonProps) {
  return (
    <button
      {...props}
      className={`cursor-pointer rounded-lg font-bold transition-all duration-200 active:scale-[0.98] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-gold disabled:cursor-not-allowed disabled:opacity-45 disabled:active:scale-100 ${
        small ? 'px-3.5 py-1.5 text-[13px]' : 'px-5 py-2.5 text-sm'
      } ${VARIANTS[variant]} ${className}`}
    />
  );
}
