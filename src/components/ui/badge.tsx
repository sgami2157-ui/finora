import * as React from "react";
import { cva, type VariantProps } from "class-variance-authority";
import { cn } from "@/lib/utils";

const badgeVariants = cva("inline-flex items-center rounded-full px-2.5 py-0.5 text-xs font-semibold", {
  variants: {
    variant: {
      muted: "bg-surface2 text-subtle",
      primary: "bg-primary/10 text-primary",
      success: "bg-success/10 text-success",
      danger: "bg-danger/10 text-danger",
      warn: "bg-warn/10 text-warn",
    },
  },
  defaultVariants: { variant: "muted" },
});
export interface BadgeProps extends React.HTMLAttributes<HTMLSpanElement>, VariantProps<typeof badgeVariants> {}
export function Badge({ className, variant, ...p }: BadgeProps) { return <span className={cn(badgeVariants({ variant }), className)} {...p} />; }
