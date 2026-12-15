-- LSP: native vim.lsp.config / vim.lsp.enable (Neovim 0.11+).
local capabilities = require('cmp_nvim_lsp').default_capabilities()

vim.opt.signcolumn = 'yes'
vim.o.winborder = 'rounded'

-- Global defaults for every server.
vim.lsp.config('*', {
    capabilities = capabilities,
})

-- Trim server filetypes to the ones Neovim actually knows:
--   .edn    -> clojure        (see set.lua)
--   .mdx    -> markdown       (see set.lua)
--   .tfvars -> terraform      (see set.lua)
vim.lsp.config('clojure_lsp', { filetypes = { 'clojure' } })
vim.lsp.config('marksman',    { filetypes = { 'markdown' } })
vim.lsp.config('terraformls', { filetypes = { 'terraform' } })

-- Pin ruff to UTF-16 so it matches basedpyright on shared buffers (avoids the
-- "buffers attached to clients with different position encodings" warning).
vim.lsp.config('ruff', {
    capabilities = vim.tbl_deep_extend('force', {}, capabilities, {
        general = { positionEncodings = { 'utf-16' } },
    }),
})

-- basedpyright inherits pyright's "**" workspace watcher, which emits a
-- $/progress cycle for every reanalysis triggered by background filesystem
-- activity. Forward only the first progress token; drop the rest so we get one
-- connect toast and silence after.
--
-- typeCheckingMode: basedpyright defaults to "recommended", which enables
-- reportAny and friends -- unusable against untyped third-party libs.
-- "standard" matches what pyright reported.
--
-- disableOrganizeImports: conform runs ruff_organize_imports (see conform.lua),
-- so basedpyright's provider would only compete with it on <leader>li.
vim.lsp.config('basedpyright', {
    -- Prefer the repo's .venv copy (same version CI runs); else `uv tool install`'s.
    cmd = function(dispatchers, config)
        local repo_bin = config.root_dir and vim.fs.joinpath(config.root_dir, '.venv/bin/basedpyright-langserver')
        local bin = repo_bin and vim.uv.fs_stat(repo_bin) and repo_bin or 'basedpyright-langserver'
        return vim.lsp.rpc.start({ bin, '--stdio' }, dispatchers,
            { cwd = config.cmd_cwd, env = config.cmd_env, detached = config.detached })
    end,
    settings = {
        basedpyright = {
            analysis = { typeCheckingMode = 'standard' },
            disableOrganizeImports = true,
        },
    },
    handlers = {
        ['$/progress'] = function(err, result, ctx)
            if result.token == (vim.g.basedpyright_progress_token or result.token) then
                vim.g.basedpyright_progress_token = result.token
                vim.lsp.handlers['$/progress'](err, result, ctx)
            end
        end,
    },
})

-- Diagnostic UI.
vim.diagnostic.config({
    float = { border = 'rounded' },
    signs = {
        text = {
            [vim.diagnostic.severity.ERROR] = '✘',
            [vim.diagnostic.severity.WARN]  = '▲',
            [vim.diagnostic.severity.HINT]  = '⚑',
            [vim.diagnostic.severity.INFO]  = '',
        },
    },
})

vim.keymap.set('n', 'gl', vim.diagnostic.open_float)

-- Buffer-local keymaps on attach. 0.11+ natively provides grn/grr/gri/gra/[d/]d,
-- so we only add gd (definition) and K (hover).
vim.api.nvim_create_autocmd('LspAttach', {
    group = vim.api.nvim_create_augroup('istrupinskiy.lsp', { clear = true }),
    callback = function(ev)
        local bufopts = { buffer = ev.buf, silent = true }
        vim.keymap.set('n', 'gd', vim.lsp.buf.definition, bufopts)
        vim.keymap.set('n', 'K', vim.lsp.buf.hover, bufopts)
        vim.keymap.set('n', '<leader>lf', function()
            vim.lsp.buf.code_action({ context = { only = { 'source.fixAll' } }, apply = true })
        end, bufopts)
        vim.keymap.set('n', '<leader>li', function()
            vim.lsp.buf.code_action({ context = { only = { 'source.organizeImports' } }, apply = true })
        end, bufopts)
    end,
})

require('mason').setup({})
require('mason-lspconfig').setup({
    ensure_installed = {
        'eslint', 'oxlint', 'lua_ls',
        'terraformls', 'clojure_lsp', 'ts_ls', 'marksman',
    },
    automatic_enable = true,
})
-- Python tools come from `uv tool install basedpyright ruff` (Mason's pypi
-- installs need a system python3), so enable them by hand.
vim.lsp.enable({ 'basedpyright', 'ruff' })

-- nvim-cmp
local luasnip = require('luasnip')
local cmp = require('cmp')
local cmp_select = { behavior = cmp.SelectBehavior.Select }
cmp.setup({
    snippet = {
        expand = function(args)
            luasnip.lsp_expand(args.body)
        end,
    },
    sources = {
        { name = 'nvim_lsp' },
        { name = 'nvim_lua' },
        { name = 'luasnip' },
        { name = 'buffer' },
    },
    mapping = cmp.mapping.preset.insert({
        ['<C-y>'] = cmp.mapping.confirm({ select = true }),
        ['<C-p>'] = cmp.mapping.select_prev_item(cmp_select),
        ['<C-n>'] = cmp.mapping.select_next_item(cmp_select),
        ['<C-u>'] = cmp.mapping.scroll_docs(-4),
        ['<C-d>'] = cmp.mapping.scroll_docs(4),
        ['<Tab>'] = cmp.mapping(function(fallback)
            if cmp.visible() then
                cmp.select_next_item()
            elseif luasnip.locally_jumpable(1) then
                luasnip.jump(1)
            else
                fallback()
            end
        end, { 'i', 's' }),
        ['<S-Tab>'] = cmp.mapping(function(fallback)
            if cmp.visible() then
                cmp.select_prev_item()
            elseif luasnip.locally_jumpable(-1) then
                luasnip.jump(-1)
            else
                fallback()
            end
        end, { 'i', 's' }),
        ['<C-Space>'] = cmp.mapping.complete(),
    }),

    enabled = function()
        return vim.bo[0].buftype ~= "prompt"
            or require("cmp_dap").is_dap_buffer()
    end
})

require("cmp").setup.filetype({ "dap-repl", "dapui_watches", "dapui_hover" }, {
    sources = {
        { name = "dap" },
    },
})

cmp.setup.cmdline('/', {
    mapping = cmp.mapping.preset.cmdline(),
    sources = {
        { name = 'buffer' }
    }
})

cmp.setup.cmdline(':', {
    mapping = cmp.mapping.preset.cmdline(),
    sources = cmp.config.sources({
        { name = 'path' }
    }, {
        {
            name = 'cmdline',
            option = {
                ignore_cmds = { 'Man', '!' }
            }
        }
    })
})
