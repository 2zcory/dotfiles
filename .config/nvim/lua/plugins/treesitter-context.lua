return {
  {
    "nvim-treesitter/nvim-treesitter-context",
    event = { "BufReadPost", "BufWritePost", "BufNewFile" },
    enabled = true,
    opts = {
      enable = true,
      max_lines = 4,
      min_window_height = 0,
      line_numbers = true,
      multiline_threshold = 20,
      trim_scope = "outer",
      mode = "cursor",
      separator = "-",
    },
    config = function(_, opts)
      require("treesitter-context").setup(opts)
      -- Highlight group nổi bật để dễ nhận biết Sticky Context
      vim.api.nvim_set_hl(0, "TreesitterContext", { bg = "#2d3139", bold = true })
      vim.api.nvim_set_hl(0, "TreesitterContextLineNumber", { fg = "#7aa2f7", bg = "#2d3139" })
      vim.api.nvim_set_hl(0, "TreesitterContextBottom", { underline = true, sp = "#7aa2f7" })
    end,
  },
}

