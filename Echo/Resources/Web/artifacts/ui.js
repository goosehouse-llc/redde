// Stand-ins for the shadcn/ui pieces Claude's components import (`@/components/ui/card` and the
// rest), drawn with Tailwind's classes, so a component written for Claude's artifacts runs here.
// A piece Redde hasn't got is a plain box with what's inside it, not a page that fails.
(function () {
  'use strict';
  var R = window.React;
  var h = R.createElement;

  function cx() {
    return Array.prototype.slice.call(arguments).filter(Boolean).join(' ');
  }

  // A plain element with classes of its own, then the caller's.
  function piece(tag, base) {
    var C = R.forwardRef(function (props, ref) {
      var p = Object.assign({}, props, { ref: ref, className: cx(base, props.className) });
      return h(tag, p);
    });
    return C;
  }

  var buttonVariants = {
    default: 'bg-slate-900 text-white hover:bg-slate-800',
    destructive: 'bg-red-600 text-white hover:bg-red-500',
    outline: 'border border-slate-300 bg-white text-slate-900 hover:bg-slate-100',
    secondary: 'bg-slate-100 text-slate-900 hover:bg-slate-200',
    ghost: 'bg-transparent text-slate-900 hover:bg-slate-100',
    link: 'bg-transparent text-slate-900 underline-offset-4 hover:underline',
  };
  var buttonSizes = { default: 'h-10 px-4 py-2', sm: 'h-9 rounded-md px-3', lg: 'h-11 rounded-md px-8', icon: 'h-10 w-10' };
  var Button = R.forwardRef(function (props, ref) {
    var p = Object.assign({}, props);
    var variant = p.variant || 'default', size = p.size || 'default';
    delete p.variant; delete p.size; delete p.asChild;
    p.ref = ref;
    p.className = cx('inline-flex items-center justify-center gap-2 whitespace-nowrap rounded-md text-sm font-medium transition-colors disabled:pointer-events-none disabled:opacity-50',
      buttonVariants[variant] || buttonVariants.default, buttonSizes[size] || buttonSizes.default, props.className);
    return h('button', p);
  });

  var badgeVariants = {
    default: 'border-transparent bg-slate-900 text-white',
    secondary: 'border-transparent bg-slate-100 text-slate-900',
    destructive: 'border-transparent bg-red-600 text-white',
    outline: 'text-slate-900',
  };
  function Badge(props) {
    var p = Object.assign({}, props);
    var v = p.variant || 'default';
    delete p.variant;
    p.className = cx('inline-flex items-center rounded-full border px-2.5 py-0.5 text-xs font-semibold', badgeVariants[v] || badgeVariants.default, props.className);
    return h('div', p);
  }

  function Alert(props) {
    var p = Object.assign({}, props);
    var v = p.variant;
    delete p.variant;
    p.role = 'alert';
    p.className = cx('relative w-full rounded-lg border p-4', v === 'destructive' ? 'border-red-500/50 text-red-600' : 'border-slate-200 text-slate-900', props.className);
    return h('div', p);
  }

  function Progress(props) {
    var value = Math.max(0, Math.min(100, Number(props.value) || 0));
    return h('div', { className: cx('relative h-4 w-full overflow-hidden rounded-full bg-slate-100', props.className), role: 'progressbar', 'aria-valuenow': value },
      h('div', { className: 'h-full bg-slate-900 transition-all', style: { width: value + '%' } }));
  }

  function Switch(props) {
    var on = !!props.checked;
    return h('button', {
      type: 'button', role: 'switch', 'aria-checked': on, id: props.id, disabled: props.disabled,
      className: cx('inline-flex h-6 w-11 shrink-0 items-center rounded-full transition-colors', on ? 'bg-slate-900' : 'bg-slate-200', props.className),
      onClick: function () { if (props.onCheckedChange) props.onCheckedChange(!on); },
    }, h('span', { className: cx('block h-5 w-5 rounded-full bg-white shadow transition-transform', on ? 'translate-x-5' : 'translate-x-0.5') }));
  }

  function Checkbox(props) {
    return h('input', {
      type: 'checkbox', id: props.id, checked: !!props.checked, disabled: props.disabled,
      className: cx('h-4 w-4 rounded border-slate-300', props.className),
      onChange: function (e) { if (props.onCheckedChange) props.onCheckedChange(e.target.checked); },
    });
  }

  function Slider(props) {
    var value = Array.isArray(props.value) ? props.value[0] : Array.isArray(props.defaultValue) ? props.defaultValue[0] : (props.value || 0);
    return h('input', {
      type: 'range', min: props.min || 0, max: props.max == null ? 100 : props.max, step: props.step || 1, value: value, disabled: props.disabled,
      className: cx('w-full accent-slate-900', props.className),
      onChange: function (e) { var n = Number(e.target.value); if (props.onValueChange) props.onValueChange([n]); },
    });
  }

  // Tabs: the value shared through a context.
  var TabsContext = R.createContext({ value: null, set: function () {} });
  function Tabs(props) {
    var own = R.useState(props.defaultValue);
    var value = props.value !== undefined ? props.value : own[0];
    var set = function (v) { own[1](v); if (props.onValueChange) props.onValueChange(v); };
    return h(TabsContext.Provider, { value: { value: value, set: set } }, h('div', { className: props.className }, props.children));
  }
  var TabsList = piece('div', 'inline-flex h-10 items-center justify-center rounded-md bg-slate-100 p-1 text-slate-500');
  function TabsTrigger(props) {
    var tabs = R.useContext(TabsContext);
    var on = tabs.value === props.value;
    return h('button', {
      type: 'button', role: 'tab', 'aria-selected': on, disabled: props.disabled,
      className: cx('inline-flex items-center justify-center whitespace-nowrap rounded-sm px-3 py-1.5 text-sm font-medium', on ? 'bg-white text-slate-900 shadow-sm' : '', props.className),
      onClick: function () { tabs.set(props.value); },
    }, props.children);
  }
  function TabsContent(props) {
    var tabs = R.useContext(TabsContext);
    return tabs.value === props.value ? h('div', { className: cx('mt-2', props.className) }, props.children) : null;
  }

  // Select: a native one, made from the SelectItems inside it.
  function items(children, out) {
    R.Children.forEach(children, function (child) {
      if (!child || !child.props) return;
      if (child.type === SelectItem) out.push({ value: child.props.value, label: child.props.children, disabled: child.props.disabled });
      else items(child.props.children, out);
    });
    return out;
  }
  function placeholderOf(children) {
    var found = null;
    R.Children.forEach(children, function (child) {
      if (found || !child || !child.props) return;
      if (child.type === SelectValue) found = child.props.placeholder || null;
      else found = placeholderOf(child.props.children);
    });
    return found;
  }
  function SelectItem() { return null; }
  function SelectValue() { return null; }
  function pass(props) { return h(R.Fragment, null, props.children); }
  function Select(props) {
    var own = R.useState(props.defaultValue || '');
    var value = props.value !== undefined ? props.value : own[0];
    var list = items(props.children, []);
    var placeholder = placeholderOf(props.children);
    return h('select', {
      value: value, disabled: props.disabled,
      className: 'h-10 w-full rounded-md border border-slate-300 bg-white px-3 text-sm text-slate-900',
      onChange: function (e) { own[1](e.target.value); if (props.onValueChange) props.onValueChange(e.target.value); },
    }, [placeholder && !value ? h('option', { key: '', value: '', disabled: true }, placeholder) : null].concat(list.map(function (item) {
      return h('option', { key: String(item.value), value: item.value, disabled: item.disabled }, item.label);
    })));
  }

  var parts = {
    Card: piece('div', 'rounded-lg border border-slate-200 bg-white text-slate-900 shadow-sm'),
    CardHeader: piece('div', 'flex flex-col space-y-1.5 p-6'),
    CardTitle: piece('h3', 'text-2xl font-semibold leading-none tracking-tight'),
    CardDescription: piece('p', 'text-sm text-slate-500'),
    CardContent: piece('div', 'p-6 pt-0'),
    CardFooter: piece('div', 'flex items-center p-6 pt-0'),
    Button: Button,
    Input: piece('input', 'flex h-10 w-full rounded-md border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 placeholder:text-slate-400'),
    Textarea: piece('textarea', 'flex min-h-[80px] w-full rounded-md border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900'),
    Label: piece('label', 'text-sm font-medium leading-none'),
    Badge: Badge,
    Alert: Alert,
    AlertTitle: piece('h5', 'mb-1 font-medium leading-none tracking-tight'),
    AlertDescription: piece('div', 'text-sm'),
    Separator: piece('div', 'h-px w-full shrink-0 bg-slate-200'),
    Progress: Progress,
    Switch: Switch,
    Checkbox: Checkbox,
    Slider: Slider,
    Tabs: Tabs, TabsList: TabsList, TabsTrigger: TabsTrigger, TabsContent: TabsContent,
    Select: Select, SelectTrigger: pass, SelectContent: pass, SelectGroup: pass, SelectItem: SelectItem, SelectValue: SelectValue,
    ScrollArea: piece('div', 'overflow-auto'),
    Skeleton: piece('div', 'animate-pulse rounded-md bg-slate-100'),
  };
  var Box = function (props) { return h('div', { className: props.className }, props.children); };

  window.ReddeUI = {
    module: function () {
      return new Proxy(parts, {
        get: function (target, name) {
          if (typeof name !== 'string' || name === '__esModule' || name === 'default') return undefined;
          return target[name] || Box;
        },
      });
    },
  };
})();
