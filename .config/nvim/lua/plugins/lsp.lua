return {
  {
    "mason-org/mason.nvim",
    opts = {},
  },
  {
    "mason-org/mason-lspconfig.nvim",
    opts = {
      ensure_installed = {
        "lua_ls",
        "ts_ls",
        "tailwindcss",
        "html",
        "cssls",
        "jsonls",
      },
    },
  },
  {
    "neovim/nvim-lspconfig",
  },
}
