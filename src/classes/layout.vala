/**
 * Parser for the presenter layout option
 *
 * This file is part of pdfpc.
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with this program; if not, write to the Free Software Foundation, Inc.,
 * 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
 */

namespace pdfpc {
    /**
     * The pieces of the presenter window that a layout places
     */
    public enum LayoutPiece {
        CURRENT,
        NEXT,
        NOTES,
        PREV_PAGE,
        NEXT_PAGE,
        TIMER,
        COUNTER,
        STATUS;

        /**
         * Whether the piece shows a page
         */
        public bool is_page() {
            switch (this) {
            case CURRENT:
            case NEXT:
            case PREV_PAGE:
            case NEXT_PAGE:
                return true;
            default:
                return false;
            }
        }

        /**
         * Whether the piece belongs to the slide area
         */
        public bool in_slide_area() {
            return this.is_page() || this == NOTES;
        }

        public static LayoutPiece? from_name(string name) {
            switch (name) {
            case "current":
                return CURRENT;
            case "next":
                return NEXT;
            case "notes":
                return NOTES;
            case "prev-page":
                return PREV_PAGE;
            case "next-page":
                return NEXT_PAGE;
            case "timer":
                return TIMER;
            case "counter":
                return COUNTER;
            case "status":
                return STATUS;
            default:
                return null;
            }
        }
    }

    public errordomain LayoutError {
        INVALID
    }

    /**
     * A node of the layout tree: either a single piece or a split
     */
    public class LayoutNode : Object {
        public bool is_split {
            get { return !this.parts.is_empty; }
        }

        /**
         * For a split: parts side by side (true) or stacked (false)
         */
        public bool horizontal = false;

        /**
         * For a piece: which one
         */
        public LayoutPiece piece = LayoutPiece.CURRENT;

        /**
         * Share of the parent split in percent, 0 if not given
         */
        public int size = 0;

        public Gee.List<LayoutNode> parts = new Gee.ArrayList<LayoutNode>();

        /**
         * The share of each part in percent. Parts without a size share
         * the rest equally; the last of them takes any rounding leftover.
         */
        public int[] shares() {
            int[] result = new int[this.parts.size];
            int left = 100;
            int unsized = 0;
            foreach (var part in this.parts) {
                left -= part.size;
                if (part.size == 0) {
                    unsized++;
                }
            }

            for (int i = 0; i < result.length; i++) {
                int size = this.parts[i].size;
                if (size == 0) {
                    size = left/unsized;
                    left -= size;
                    unsized--;
                }
                result[i] = size;
            }

            return result;
        }

        public bool contains(LayoutPiece p) {
            if (!this.is_split) {
                return this.piece == p;
            }
            foreach (var part in this.parts) {
                if (part.contains(p)) {
                    return true;
                }
            }
            return false;
        }

        private int count_in_slide_area() {
            if (!this.is_split) {
                return this.piece.in_slide_area() ? 1 : 0;
            }
            int n = 0;
            foreach (var part in this.parts) {
                n += part.count_in_slide_area();
            }
            return n;
        }

        /**
         * The smallest subtree that contains every piece of the slide area
         */
        public LayoutNode slide_area() {
            int total = this.count_in_slide_area();
            foreach (var part in this.parts) {
                if (part.count_in_slide_area() == total) {
                    return part.slide_area();
                }
            }
            return this;
        }
    }

    /**
     * Parses the layout option, e.g.
     * v(h(current:60,next),h(status,timer,counter))
     */
    public class Layout {
        private string text;
        private int pos = 0;
        private Gee.Set<LayoutPiece> used = new Gee.HashSet<LayoutPiece>();

        private Layout(string text) {
            this.text = text;
        }

        public static LayoutNode parse(string text) throws LayoutError {
            var parser = new Layout(text);
            var root = parser.parse_node();
            if (parser.pos < text.length) {
                throw parser.syntax_error();
            }
            if (!root.contains(LayoutPiece.CURRENT)) {
                throw new LayoutError.INVALID("'current' is missing");
            }
            return root;
        }

        /**
         * The layout described by the deprecated size options. Values of 0
         * or 100, which collapsed a view before, become 1 or 99.
         */
        public static string from_options(uint current_size,
            uint current_height, uint next_height, uint status_height) {
            return "v(h(v(current:%u,h(prev-page,next-page)):%u,v(next:%u,notes)):%u,h(status,timer,counter))".printf(
                current_height.clamp(1, 99), current_size.clamp(1, 99),
                next_height.clamp(1, 99), 100 - status_height.clamp(1, 99));
        }

        private LayoutError syntax_error() {
            if (this.pos >= this.text.length) {
                return new LayoutError.INVALID("syntax error at the end");
            }
            return new LayoutError.INVALID("syntax error at '%s'",
                this.text.substring(this.pos));
        }

        private char peek() {
            return (this.pos < this.text.length) ? this.text[this.pos] : '\0';
        }

        private string read_name() {
            int start = this.pos;
            while (this.peek().islower() || this.peek() == '-') {
                this.pos++;
            }
            return this.text.substring(start, this.pos - start);
        }

        private string read_digits() {
            int start = this.pos;
            while (this.peek().isdigit()) {
                this.pos++;
            }
            return this.text.substring(start, this.pos - start);
        }

        private LayoutNode parse_node() throws LayoutError {
            var node = new LayoutNode();
            string name = this.read_name();
            if (name == "") {
                throw this.syntax_error();
            }

            if ((name == "h" || name == "v") && this.peek() == '(') {
                node.horizontal = (name == "h");
                do {
                    this.pos++;
                    node.parts.add(this.parse_node());
                } while (this.peek() == ',');
                if (this.peek() != ')') {
                    throw this.syntax_error();
                }
                this.pos++;
                if (node.parts.size < 2) {
                    throw new LayoutError.INVALID(
                        "%s(...) needs at least two parts", name);
                }
                this.check_sizes(node);
            } else {
                LayoutPiece? piece = LayoutPiece.from_name(name);
                if (piece == null) {
                    throw new LayoutError.INVALID("unknown piece '%s'", name);
                }
                if (!this.used.add(piece)) {
                    throw new LayoutError.INVALID("'%s' is used twice", name);
                }
                node.piece = piece;
            }

            if (this.peek() == ':') {
                this.pos++;
                string digits = this.read_digits();
                if (digits == "") {
                    throw this.syntax_error();
                }
                node.size = int.parse(digits);
                if (node.size < 1 || node.size > 99) {
                    throw new LayoutError.INVALID(
                        "size %s is not between 1 and 99", digits);
                }
            }

            return node;
        }

        private void check_sizes(LayoutNode node) throws LayoutError {
            string name = node.horizontal ? "h" : "v";
            int sum = 0;
            bool unsized = false;
            foreach (var part in node.parts) {
                sum += part.size;
                unsized = unsized || part.size == 0;
            }
            if (unsized && sum >= 100) {
                throw new LayoutError.INVALID(
                    "sizes in %s(...) must add up to less than 100", name);
            }
            if (!unsized && sum != 100) {
                throw new LayoutError.INVALID(
                    "sizes in %s(...) must add up to 100", name);
            }
        }
    }
}
