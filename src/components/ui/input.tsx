import * as React from "react";
import { cn } from "@/lib/utils";

const Input = React.forwardRef<HTMLInputElement, React.InputHTMLAttributes<HTMLInputElement>>(({ className, type, ...p }, ref) => (
  <input ref={ref} type={type} className={cn(
    "flex h-10 w-full rounded-lg border border-line bg-surface px-3 py-0 text-sm text-ink placeholder:text-subtle focus-visible:border-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary/30 disabled:cursor-not-allowed disabled:opacity-50",
    className)} {...p} />
));
Input.displayName = "Input";
const Label = React.forwardRef<HTMLLabelElement, React.LabelHTMLAttributes<HTMLLabelElement>>(({ className, ...p }, ref) => (
  <label ref={ref} className={cn("text-sm font-medium leading-none text-ink", className)} {...p} />
));
Label.displayName = "Label";
export { Input, Label };
