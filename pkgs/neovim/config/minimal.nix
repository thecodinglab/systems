{ pkgs, lib, ... }:
{
  extraPackages = [ pkgs.ripgrep ];

  # Startup: byte-compiled lua behind neovim's module cache, the plugins
  # that are always there merged into one pack, and every plugin that is
  # only wanted now and then loaded by lz.n on first use (see `lazyLoad`).
  luaLoader.enable = true;
  performance = {
    byteCompileLua = {
      enable = true;
      plugins = true;
      nvimRuntime = true;
      luaLib = true;
    };
    combinePlugins = {
      enable = true;
      # finds its compiled fuzzy matcher relative to its own directory
      standalonePlugins = [ "blink.cmp" ];
    };
  };

  globals = {
    mapleader = " ";
    maplocalleader = " ";

    # disable netrw
    loaded_netrw = 1;
    loaded_netrwPlugin = 1;
  };

  opts = {
    fileencoding = "utf-8";
    spelllang = "en";

    # line handling
    number = true;
    relativenumber = true;
    # the cursor in the middle; in file windows all the way to the first
    # and last line, see lua/system/centered.lua
    scrolloff = 999;
    sidescrolloff = 8;
    wrap = false;

    cursorline = true;
    cursorlineopt = "number";
    splitright = true;

    # file backups
    backup = false;
    writebackup = false;
    swapfile = false;
    undofile = true;

    # indents
    expandtab = true;
    shiftwidth = 2;
    tabstop = 2;

    # other
    showmode = false;
    termguicolors = true;

    # one border for every float: hover, signature help, completion, fzf
    winborder = "rounded";

    # nothing below the last line, whatever the background
    fillchars = {
      eob = " ";
    };

    mouse = "";
    shortmess = "IF";

    listchars = {
      eol = "¬";
      tab = "▸ ";
      trail = "×";
    };

    # set update time for lsp hover
    updatetime = 100;

    # t: auto wrap text
    # c: auto wrap comments
    # r: auto insert comment leader when hitting <enter> in insert mode
    # q: allow re-formatting comments
    # j: remove comment leader when joining lines
    formatoptions = "tcrqj";

    # folding
    foldlevel = 99;
    foldlevelstart = 99;
    foldenable = true;
  };

  extraConfigLuaPre = lib.strings.concatStrings (
    [
      ''
        if vim.g.neovide then
          vim.o.guifont = "JetBrainsMono Nerd Font Mono:h14"
          vim.g.neovide_cursor_trail_size = 0
        end
      ''
    ]
    ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
      ''
        if vim.trim(vim.fn.system("defaults read -g AppleInterfaceStyle")) == "Dark" then
          vim.opt.background = "dark"
        else
          vim.opt.background = "light"
        end
      ''
    ]
  );

  keymaps = [
    # clear highlights
    {
      key = "<ESC>";
      mode = [ "n" ];
      action = "<cmd>noh<cr>";
    }

    # stay in visual mode after changing indentation
    {
      key = ">";
      mode = [ "v" ];
      action = ">gv";
    }
    {
      key = "<";
      mode = [ "v" ];
      action = "<gv";
    }

    # copy to system clipboard
    {
      key = "<leader>y";
      mode = [
        "n"
        "v"
      ];
      action = "\"+y";
    }

    # open file explorer
    {
      key = "-";
      mode = [ "n" ];
      action = "<cmd>Oil<cr>";
    }

    # search
    {
      key = "<leader>fp";
      mode = [ "n" ];
      action = "<cmd>FzfLua resume<cr>";
    }
    {
      key = "<leader>ff";
      mode = [ "n" ];
      action = "<cmd>FzfLua files<cr>";
    }
    {
      key = "<leader>fs";
      mode = [ "n" ];
      action = "<cmd>FzfLua live_grep<cr>";
    }
    {
      key = "<leader>fb";
      mode = [ "n" ];
      action = "<cmd>FzfLua buffers<cr>";
    }
    {
      key = "<leader>fh";
      mode = [ "n" ];
      action = "<cmd>FzfLua helptags<cr>";
    }
    {
      key = "<leader>fd";
      mode = [ "n" ];
      action = "<cmd>FzfLua diagnostics_workspace<cr>";
    }

    # resize pane
    {
      key = "<A-h>";
      mode = [ "n" ];
      action = "<cmd>vertical resize -10<cr>";
    }
    {
      key = "<A-j>";
      mode = [ "n" ];
      action = "<cmd>resize +10<cr>";
    }
    {
      key = "<A-k>";
      mode = [ "n" ];
      action = "<cmd>resize -10<cr>";
    }
    {
      key = "<A-l>";
      mode = [ "n" ];
      action = "<cmd>vertical resize +10<cr>";
    }
  ];

  # The palette the rest of the system is drawn in (see the theme module) as
  # a colorscheme of its own: neovim reloads the loaded colorscheme whenever
  # 'background' changes, so it takes the light or the dark half from the
  # background detected above, and again when the terminal reports another.
  extraFiles."lua/system/palette.lua".text = ''
    local palettes = vim.json.decode([[${
      builtins.toJSON (
        lib.mapAttrs (_: lib.mapAttrs (_: hex: "#${hex}")) (
          removeAttrs (import ../../../modules/home-manager/theme/palette.nix) [ "selection" ]
        )
      )
    }]])
    local selections = vim.json.decode([[${
      builtins.toJSON (
        lib.mapAttrs (_: hex: "#${hex}") (import ../../../modules/home-manager/theme/palette.nix).selection
      )
    }]])

    -- the half of the palette for the current 'background'
    return function()
      local appearance = palettes[vim.o.background] and vim.o.background or "dark"
      return palettes[appearance], selections[appearance]
    end
  '';

  extraFiles."colors/system.lua".text = ''
    local p, selection = require("system.palette")()

    vim.cmd.highlight("clear")
    vim.g.colors_name = "system"

    local function mix(from, to, amount)
      local out = "#"
      for i = 2, 6, 2 do
        local a, b = tonumber(from:sub(i, i + 1), 16), tonumber(to:sub(i, i + 1), 16)
        out = out .. string.format("%02x", math.floor(a + (b - a) * amount + 0.5))
      end
      return out
    end

    -- the tiers, see the palette
    local ground, raised, rule = p.base00, p.base01, p.base02
    local dim, muted, ink, strong = p.base03, p.base04, p.base05, p.base06
    local red, orange, amber, green = p.base08, p.base09, p.base0A, p.base0B
    local cyan, blue, purple = p.base0C, p.base0D, p.base0E

    -- Quiet Colour: what you wrote is in the ink, comments and punctuation
    -- in the grey, operators a step toward it. Each kind of word the
    -- language supplies has a hue: keywords purple, functions blue, types
    -- cyan, strings green, numbers and constants amber. Builtins keep the
    -- strong ink. Red is an error and orange a warning, never syntax.
    local groups = {
      Normal = { fg = ink, bg = ground },
      NormalNC = { link = "Normal" },
      NormalFloat = { fg = ink, bg = raised },
      FloatBorder = { fg = dim, bg = raised },
      FloatTitle = { fg = strong, bg = raised, bold = true },
      Pmenu = { fg = ink, bg = raised },
      PmenuSel = { fg = strong, bg = rule, bold = true },
      PmenuMatch = { fg = strong, bold = true },
      PmenuMatchSel = { fg = strong, bg = rule, bold = true },
      PmenuSbar = { bg = raised },
      PmenuThumb = { bg = dim },

      CursorLine = { bg = raised },
      CursorColumn = { bg = raised },
      ColorColumn = { bg = raised },
      CursorLineNr = { fg = strong, bg = raised },
      LineNr = { fg = dim },
      SignColumn = { fg = dim },
      FoldColumn = { fg = dim },
      Folded = { fg = dim, bg = raised },
      EndOfBuffer = { link = "NonText" },
      NonText = { fg = dim },
      Whitespace = { fg = rule },
      SpecialKey = { fg = dim },
      Conceal = { fg = dim },

      Visual = { bg = selection },
      VisualNOS = { link = "Visual" },
      -- found text is a signal, so it is the one ground laid in a hue
      Search = { fg = ground, bg = amber },
      CurSearch = { fg = ground, bg = orange, bold = true },
      IncSearch = { link = "CurSearch" },
      Substitute = { link = "CurSearch" },
      MatchParen = { bg = rule, bold = true },
      QuickFixLine = { bg = raised, bold = true },

      -- splits are told apart by a quiet line, the comment grey, like the
      -- border round the active tmux pane
      WinSeparator = { fg = dim },
      StatusLine = { fg = ink, bg = raised },
      StatusLineNC = { fg = dim, bg = raised },
      TabLine = { fg = dim, bg = raised },
      TabLineFill = { bg = raised },
      TabLineSel = { fg = strong, bg = ground, bold = true },
      WinBar = { fg = ink, bold = true },
      WinBarNC = { fg = dim },

      Title = { fg = strong, bold = true },
      Directory = { fg = strong },
      ModeMsg = { fg = strong, bold = true },
      MoreMsg = { fg = ink },
      Question = { fg = ink },
      OkMsg = { fg = green },
      ErrorMsg = { fg = red },
      WarningMsg = { fg = orange },

      Comment = { fg = dim, italic = true },
      Constant = { fg = amber },
      String = { fg = green },
      Character = { link = "String" },
      Number = { fg = amber },
      Boolean = { fg = amber },
      Float = { fg = amber },
      Identifier = { fg = ink },
      Function = { fg = blue },
      Statement = { fg = purple },
      Keyword = { link = "Statement" },
      Conditional = { link = "Statement" },
      Repeat = { link = "Statement" },
      Label = { link = "Statement" },
      Exception = { link = "Statement" },
      Operator = { fg = muted },
      PreProc = { fg = dim },
      Include = { link = "Statement" },
      Define = { link = "Statement" },
      Macro = { link = "Function" },
      Type = { fg = cyan },
      StorageClass = { link = "Statement" },
      Structure = { link = "Statement" },
      Typedef = { link = "Statement" },
      Special = { fg = strong },
      SpecialChar = { fg = amber },
      Tag = { fg = blue },
      Delimiter = { fg = dim },
      Debug = { fg = dim },
      Underlined = { underline = true },
      Error = { fg = red },
      Todo = { fg = strong, bold = true },

      ["@variable"] = { fg = ink },
      ["@variable.builtin"] = { fg = strong, italic = true },
      ["@variable.parameter"] = { fg = ink },
      ["@variable.member"] = { fg = ink },
      ["@property"] = { fg = ink },
      ["@module"] = { fg = ink },
      ["@constant"] = { link = "Constant" },
      ["@constant.builtin"] = { link = "Constant" },
      ["@string"] = { link = "String" },
      ["@string.escape"] = { link = "SpecialChar" },
      ["@string.special"] = { link = "SpecialChar" },
      ["@type"] = { link = "Type" },
      ["@type.builtin"] = { link = "Type" },
      ["@attribute"] = { fg = dim },
      ["@function"] = { link = "Function" },
      ["@function.builtin"] = { link = "Function" },
      ["@constructor"] = { link = "Type" },
      ["@operator"] = { link = "Operator" },
      ["@keyword"] = { link = "Statement" },
      ["@punctuation"] = { link = "Delimiter" },
      ["@punctuation.special"] = { fg = amber },
      ["@tag"] = { link = "Tag" },
      ["@tag.attribute"] = { fg = ink },
      ["@tag.delimiter"] = { link = "Delimiter" },
      ["@comment"] = { link = "Comment" },
      ["@comment.error"] = { fg = red, bold = true },
      ["@comment.warning"] = { fg = orange, bold = true },
      ["@comment.todo"] = { link = "Todo" },
      ["@comment.note"] = { fg = blue, bold = true },
      ["@markup.heading"] = { link = "Title" },
      ["@markup.strong"] = { bold = true },
      ["@markup.italic"] = { italic = true },
      ["@markup.strikethrough"] = { strikethrough = true },
      ["@markup.link"] = { fg = blue },
      ["@markup.link.url"] = { fg = blue, underline = true },
      ["@markup.raw"] = { fg = green },
      ["@markup.quote"] = { fg = dim, italic = true },
      ["@markup.list"] = { fg = dim },
      ["@diff.plus"] = { fg = green },
      ["@diff.minus"] = { fg = red },
      ["@diff.delta"] = { fg = orange },

      Added = { fg = green },
      Changed = { fg = orange },
      Removed = { fg = red },
      DiffAdd = { bg = mix(ground, green, 0.16) },
      DiffChange = { bg = mix(ground, blue, 0.10) },
      DiffText = { bg = mix(ground, blue, 0.28) },
      DiffDelete = { fg = mix(ground, red, 0.5), bg = mix(ground, red, 0.12) },

      DiagnosticError = { fg = red },
      DiagnosticWarn = { fg = orange },
      DiagnosticInfo = { fg = blue },
      DiagnosticHint = { fg = dim },
      DiagnosticOk = { fg = green },
      DiagnosticUnderlineError = { undercurl = true, sp = red },
      DiagnosticUnderlineWarn = { undercurl = true, sp = orange },
      DiagnosticUnderlineInfo = { undercurl = true, sp = blue },
      DiagnosticUnderlineHint = { undercurl = true, sp = dim },
      DiagnosticUnderlineOk = { undercurl = true, sp = green },
      DiagnosticUnnecessary = { fg = dim },
      DiagnosticDeprecated = { strikethrough = true },
      SpellBad = { undercurl = true, sp = red },
      SpellCap = { undercurl = true, sp = orange },
      SpellLocal = { undercurl = true, sp = blue },
      SpellRare = { undercurl = true, sp = blue },

      LspReferenceText = { bg = rule },
      LspReferenceRead = { bg = rule },
      LspReferenceWrite = { bg = rule, bold = true },
      LspInlayHint = { fg = dim, italic = true },
      LspSignatureActiveParameter = { bold = true, underline = true },

      -- fzf-lua picks named X11 colours of its own (CadetBlue1, LightGreen,
      -- PaleVioletRed1...) for anything not linked to a standard group;
      -- these are context, so the grey, and what you act on the strong ink
      FzfLuaHeaderBind = { fg = strong, bold = true },
      FzfLuaHeaderText = { fg = dim },
      FzfLuaPathColNr = { fg = dim },
      FzfLuaPathLineNr = { fg = dim },
      FzfLuaLivePrompt = { fg = strong },
      FzfLuaLiveSym = { fg = strong },
      FzfLuaBufNr = { fg = dim },
      FzfLuaBufFlagCur = { fg = strong, bold = true },
      FzfLuaBufFlagAlt = { fg = dim },
      FzfLuaTabTitle = { fg = strong, bold = true },
      FzfLuaTabMarker = { fg = strong, bold = true },

      -- obsidian.nvim brings a palette of its own; the writing setup tells
      -- it to keep these (`default = true` in its hl_groups)
      ObsidianTodo = { fg = strong, bold = true },
      ObsidianDone = { fg = green, bold = true },
      ObsidianRightArrow = { fg = amber, bold = true },
      ObsidianTilde = { fg = dim, bold = true },
      ObsidianImportant = { fg = orange, bold = true },
      ObsidianBullet = { fg = dim, bold = true },
      ObsidianRefText = { fg = blue, underline = true },
      ObsidianExtLinkIcon = { fg = blue },
      ObsidianTag = { fg = cyan, italic = true },
      ObsidianBlockID = { fg = dim, italic = true },
      ObsidianHighlightText = { bg = mix(ground, amber, 0.25) },
    }

    -- let the terminal's translucency show through the editor
    if vim.env.TERMINAL_BACKGROUND_TRANSPARENT == "1" then
      groups.Normal.bg = nil
    end

    for name, spec in pairs(groups) do
      vim.api.nvim_set_hl(0, name, spec)
    end

    -- :terminal in the same sixteen colours as the terminal around it
    for index, slot in ipairs({
      "base00", "base08", "base0B", "base0A", "base0D", "base0E", "base0C", "base05",
      "base03", "base08", "base0B", "base0A", "base0D", "base0E", "base0C", "base07",
    }) do
      vim.g["terminal_color_" .. (index - 1)] = p[slot]
    end
  '';
  colorscheme = "system";

  # The status line reads as the tmux one does: no blocks, the mode named in
  # the strong ink, or in a hue while it is anything but normal, the branch
  # in the grey and the file in the ink. lualine loads themes with dofile,
  # so it takes the other half when 'background' changes.
  extraFiles."lua/lualine/themes/system.lua".text = ''
    local p = require("system.palette")()
    local raised, dim, ink, strong = p.base01, p.base03, p.base05, p.base06

    local function mode(fg)
      return {
        a = { fg = fg, bg = raised, gui = "bold" },
        b = { fg = dim, bg = raised },
        c = { fg = ink, bg = raised },
      }
    end

    return {
      normal = mode(strong),
      command = mode(strong),
      insert = mode(p.base0D),
      visual = mode(p.base0E),
      replace = mode(p.base0A),
      terminal = mode(p.base0C),
      inactive = {
        a = { fg = dim, bg = raised },
        b = { fg = dim, bg = raised },
        c = { fg = dim, bg = raised },
      },
    }
  '';

  extraFiles."lua/system/centered.lua".text = ''
    -- Keeps the cursor on the middle row of the window, at the top and bottom of
    -- the file as well. 'scrolloff' centres it everywhere else, but it cannot
    -- scroll above the first line or past the last one, and a `zz` after every
    -- move draws a frame before it corrects it. Here the view is set before
    -- neovim redraws, so every frame it draws has the cursor in the middle.
    -- Blank virtual lines above the first line give the top of the file
    -- something to scroll into; below the last line neovim scrolls by itself.
    local api = vim.api
    local ns = api.nvim_create_namespace("system.centered")
    local group = api.nvim_create_augroup("system.centered", { clear = true })

    -- files only, in windows of their own; a file browser, a picker or a
    -- terminal keeps the global 'scrolloff'
    local function managed(win)
      if not api.nvim_win_is_valid(win) or api.nvim_win_get_config(win).relative ~= "" then
        return false
      end
      return vim.bo[api.nvim_win_get_buf(win)].buftype == "" and not vim.wo[win].diff
    end

    -- A blank virtual line above line 1 for every screen line, enough for any
    -- window the buffer is shown in. When lines are added above line 1 the mark
    -- moves down with them, and back up it goes.
    local function pad(buf)
      local lines = vim.o.lines
      local mark = api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })[1]
      if mark and mark[2] == 0 and #mark[4].virt_lines == lines then
        return
      end
      local blank = {}
      for i = 1, lines do
        blank[i] = { { "", "" } }
      end
      api.nvim_buf_set_extmark(buf, ns, 0, 0, {
        id = mark and mark[1] or nil,
        virt_lines = blank,
        virt_lines_above = true,
        right_gravity = false,
        undo_restore = false,
      })
    end

    -- screen lines of the virtual and filler lines above `lnum`
    local function fill(win, lnum)
      return api.nvim_win_text_height(win, { start_row = lnum - 1, end_row = lnum - 1, end_vcol = 0 }).fill
    end

    -- screen lines of the text from `first` to `last`, without the filler above
    local function text(win, first, last)
      return api.nvim_win_text_height(win, { start_row = first - 1, end_row = last - 1 }).all - fill(win, first)
    end

    -- the view that puts the cursor on the middle row
    local function view(win)
      local cursor = vim.fn.winsaveview()
      local lnum = cursor.lnum
      local folded = vim.fn.foldclosed(lnum) ~= -1
      if folded then
        lnum = vim.fn.foldclosed(lnum)
      end
      local wrap = vim.wo[win].wrap

      -- the screen lines wanted above the cursor, less those of its own line
      -- when that wraps
      local need = math.ceil(vim.fn.winheight(win) / 2) - 1
      if wrap and not folded then
        local upto = api.nvim_win_text_height(win, {
          start_row = lnum - 1,
          end_row = lnum - 1,
          end_vcol = vim.fn.virtcol("."),
        })
        need = need - (upto.all - upto.fill - 1)
      end

      -- walk up from the cursor's line until that many are above it; a wrapped
      -- line that does not fit whole is shown from one of its screen lines on
      local topline, topfill, skip = lnum, 0, math.max(0, -need)
      while need > 0 do
        local above = fill(win, topline)
        if need <= above or topline == 1 then
          topfill = math.min(need, above)
          break
        end
        need = need - above
        local prev = topline - 1
        if vim.fn.foldclosed(prev) ~= -1 then
          prev = vim.fn.foldclosed(prev)
        end
        local rows = text(win, prev, topline - 1)
        topline = prev
        if rows > need then
          skip = rows - need
          break
        end
        need = need - rows
      end

      local skipcol = 0
      if skip > 0 and wrap then
        local width = vim.fn.winwidth(win) - vim.fn.getwininfo(win)[1].textoff
        skipcol = width + (skip - 1) * (width - vim.fn.strdisplaywidth(vim.o.showbreak))
      end
      return cursor, topline, topfill, skipcol
    end

    local function center(win, redrawing)
      if not managed(win) then
        return
      end
      api.nvim_win_call(win, function()
        if not redrawing then
          pad(api.nvim_win_get_buf(win))
          if api.nvim_get_option_value("scrolloff", { scope = "local", win = win }) ~= 0 then
            vim.wo[win].scrolloff = 0
          end
          if not vim.wo[win].smoothscroll then
            vim.wo[win].smoothscroll = true
          end
        end
        local current, topline, topfill, skipcol = view(win)
        if current.topline ~= topline or current.topfill ~= topfill or current.skipcol ~= skipcol then
          vim.fn.winrestview({ topline = topline, topfill = topfill, skipcol = skipcol })
        end
      end)
    end

    local function center_current()
      center(api.nvim_get_current_win())
    end

    -- These all come before the redraw.
    api.nvim_create_autocmd({
      "BufWinEnter",
      "WinEnter",
      "CursorMoved",
      "CursorMovedI",
      "TextChanged",
      "TextChangedI",
    }, {
      group = group,
      callback = center_current,
    })

    -- Scrolling without moving the cursor (zt, zb, ...) would take it off the
    -- middle row, so the view goes back to it.
    api.nvim_create_autocmd("WinScrolled", {
      group = group,
      callback = function()
        for id in pairs(vim.v.event) do
          local win = tonumber(id)
          if win then
            center(win)
          end
        end
      end,
    })

    api.nvim_create_autocmd({ "WinResized", "VimResized" }, {
      group = group,
      callback = function()
        for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
          center(win)
        end
      end,
    })

    api.nvim_create_autocmd("BufWinEnter", {
      group = group,
      callback = function()
        local win = api.nvim_get_current_win()
        if not managed(win) then
          vim.wo[win].scrolloff = -1
        end
      end,
    })

    -- Handlers that run after the ones above can still add or take away
    -- virtual lines above the cursor: the diagnostics under the line just left
    -- go once the cursor is off it. Right before drawing, the view is checked
    -- once more; it is nearly always right already and left alone.
    api.nvim_set_decoration_provider(ns, {
      on_start = function()
        center(api.nvim_get_current_win(), true)
      end,
    })

    -- Incremental search shows its matches with the window's 'scrolloff', so
    -- while a search is typed it centres them again.
    api.nvim_create_autocmd("CmdlineEnter", {
      group = group,
      pattern = { "/", "?" },
      callback = function()
        if managed(api.nvim_get_current_win()) then
          vim.wo.scrolloff = 999
        end
      end,
    })
    api.nvim_create_autocmd("CmdlineLeave", {
      group = group,
      pattern = { "/", "?" },
      callback = function()
        if managed(api.nvim_get_current_win()) then
          vim.wo.scrolloff = 0
        end
      end,
    })

    -- with the cursor held in the middle, scrolling a line is moving a line
    vim.keymap.set({ "n", "x" }, "<C-e>", "j")
    vim.keymap.set({ "n", "x" }, "<C-y>", "k")
  '';

  extraConfigLua = ''
    require("system.centered")

    -- fzf-lua loads on first use; whatever asks vim.ui.select before then
    -- loads it, and it puts its own vim.ui.select in place of this one
    do
      local builtin = vim.ui.select
      local function select(...)
        require("lz.n").trigger_load("fzf-lua")
        if vim.ui.select == select then
          vim.ui.select = builtin
        end
        return vim.ui.select(...)
      end
      vim.ui.select = select
    end

    -- tmux-navigator only knows tmux; inside devtools move to the devtools pane
    -- next to the editor once there is no split left in that direction
    if vim.env.DEVTOOLS_PANE ~= nil and vim.env.TMUX == nil then
      vim.g.tmux_navigator_no_mappings = 1
      for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
        local function navigate()
          local win = vim.api.nvim_get_current_win()
          vim.cmd.wincmd(key)
          if vim.api.nvim_get_current_win() == win then
            vim.system({ "devtools", "pane", "focus", "--direction", direction })
          end
        end
        vim.keymap.set("n", "<C-" .. key .. ">", navigate, { silent = true })
        vim.keymap.set("n", "<C-w>" .. key, navigate, { silent = true })
      end
    end
  '';

  autoCmd = [
    # highlight text on yank
    {
      event = [ "TextYankPost" ];
      callback = lib.nixvim.mkRaw ''
        function()
          vim.hl.on_yank()
        end
      '';
    }

    # remove quickfix entries with `dd`
    {
      event = [ "FileType" ];
      pattern = [ "qf" ];
      callback = lib.nixvim.mkRaw ''
        function(args)
          vim.keymap.set("n", "dd", function()
            local idx = vim.fn.line(".")
            local items = vim.fn.getqflist()
            table.remove(items, idx)
            vim.fn.setqflist(items, "r")
            if #items > 0 then
              vim.cmd(math.min(idx, #items) .. "cfirst")
              vim.cmd.copen()
            end
          end, { buffer = args.buf })
        end
      '';
    }
  ];

  plugins = {
    lualine = {
      enable = true;
      settings = {
        options = {
          icons_enabled = false;
          theme = "system";
          # square boxes instead of angled powerline separators
          component_separators = "";
          section_separators = "";
          globalstatus = true;
        };
        sections = {
          lualine_a = [ "mode" ];
          lualine_b = [ "branch" ];
          lualine_c = [ "filename" ];
          lualine_x = [ "diagnostics" ];
          lualine_y = [ "filetype" ];
          lualine_z = [ "location" ];
        };
        inactive_sections = {
          lualine_a = [ ];
          lualine_b = [ ];
          lualine_c = [ "filename" ];
          lualine_x = [ "location" ];
          lualine_y = [ ];
          lualine_z = [ ];
        };
      };
    };

    lz-n.enable = true;

    fzf-lua = {
      enable = true;
      # raw, because nixvim drops an empty attrset and fzf-lua would then
      # never register itself as vim.ui.select
      settings.ui_select = lib.nixvim.mkRaw "{}";
      # it takes over vim.ui.select once loaded, see extraConfigLua
      lazyLoad.settings.cmd = "FzfLua";
    };

    oil = {
      enable = true;
      settings = {
        default_file_explorer = true;
        skip_confirm_for_simple_edits = true;
      };
    };

    nvim-surround.enable = true;
    undotree = {
      enable = true;
      lazyLoad.settings.cmd = [
        "UndotreeToggle"
        "UndotreeShow"
        "UndotreeFocus"
      ];
    };

    tmux-navigator = {
      enable = true;
      keymaps = [
        {
          action = "left";
          key = "<C-w>h";
        }
        {
          action = "down";
          key = "<C-w>j";
        }
        {
          action = "up";
          key = "<C-w>k";
        }
        {
          action = "right";
          key = "<C-w>l";
        }
      ];
    };

    # file icons in the ink of whatever they sit in rather than one colour
    # per language, in the finder, the file browser and the status line
    web-devicons = {
      enable = true;
      settings.color_icons = false;
    };
  };
}
